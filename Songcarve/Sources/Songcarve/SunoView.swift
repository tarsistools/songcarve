import SwiftUI
import AppKit
import WebKit
import SongcarveCore

// MARK: - Suno account state

@MainActor
final class SunoAccountModel: ObservableObject {
    @Published var clientToken: String?
    @Published var account: SunoAccountInfo?
    @Published var songs: [SunoSong] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var hasMore = false
    @Published var imports: [String: ImportState] = [:]
    @Published var connectError: String?
    @Published var isConnecting = false
    @Published var loginPresented = false

    private var page = 0
    private var didAutoLoad = false

    init() {
        clientToken = SunoKeychain.load()
    }

    var isConnected: Bool { clientToken != nil }

    // MARK: Connect / disconnect

    func connect(withRaw raw: String) async {
        guard let token = SunoClient.normalizeClientToken(raw) else {
            connectError = T("Eso no parece una cookie __client válida. Copia su valor completo (es largo, suele empezar por «eyJ…») o pega la cabecera Cookie entera.")
            return
        }
        isConnecting = true
        connectError = nil
        loadError = nil
        do {
            let (info, _) = try await SunoClient.fetchAccount(clientToken: token)
            if !SunoKeychain.save(token: token) {
                connectError = T("No se pudo guardar la sesión en el Llavero de macOS.")
            }
            clientToken = token
            account = info
            isConnecting = false
            didAutoLoad = true
            await loadSongs(reset: true)
        } catch {
            isConnecting = false
            connectError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func refresh() async {
        guard let token = clientToken else { return }
        loadError = nil
        if !token.hasPrefix("__session."), let (info, _) = try? await SunoClient.fetchAccount(clientToken: token) {
            account = info
        }
        await loadSongs(reset: true)
    }

    func ensureLoaded() {
        guard isConnected, !didAutoLoad else { return }
        didAutoLoad = true
        Task { await refresh() }
    }

    func loadSongs(reset: Bool) async {
        guard let token = clientToken, !isLoading else { return }
        isLoading = true
        loadError = nil
        if reset { page = 0 }
        do {
            let pageSongs: [SunoSong]
            let more: Bool
            if token.hasPrefix("__session.") {
                (pageSongs, more) = try await fetchSongsWithSessionJWT(String(token.dropFirst("__session.".count)), page: page)
            } else {
                (pageSongs, more) = try await SunoClient.fetchSongs(clientToken: token, page: page)
            }
            if reset {
                songs = pageSongs
            } else {
                let existing = Set(songs.map { $0.id })
                songs.append(contentsOf: pageSongs.filter { !existing.contains($0.id) })
            }
            hasMore = more
        } catch {
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func loadMore() async {
        guard hasMore, !isLoading else { return }
        page += 1
        await loadSongs(reset: false)
    }

    func disconnect() {
        SunoKeychain.delete()
        clientToken = nil
        account = nil
        songs = []
        hasMore = false
        loadError = nil
        connectError = nil
        imports = [:]
        isLoading = false
        didAutoLoad = false
        page = 0
        // Also sign out of the embedded web view's cookie jar.
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }

    /// Reads the Suno session cookies from the embedded login web view and connects with the `__client` token.
    func finishWebLogin() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            let sunoCookies = cookies.filter { $0.domain.lowercased().contains("suno.com") }
            let client = sunoCookies.first { $0.name == "__client" }?.value
            let session = sunoCookies.first { $0.name == "__session" }?.value
            Task { @MainActor in
                guard let self else { return }
                if let client, !client.isEmpty {
                    self.loginPresented = false
                    await self.connect(withRaw: "__client=\(client)")
                } else if let session, !session.isEmpty, session.split(separator: ".").count == 3 {
                    // A short-lived __session JWT is enough to validate and list songs for this session.
                    self.loginPresented = false
                    await self.connectWithSessionJWT(session)
                } else {
                    self.connectError = T("Aún no se ha detectado la sesión de Suno. Termina de iniciar sesión en la ventana (acepta las cookies si te lo pide) y vuelve a pulsar «Ya inicié sesión». Si usaste «Continuar con Google» y no carga, entra con tu correo o pega la cookie __client manualmente.")
                }
            }
        }
    }

    /// Fallback when only the short-lived `__session` JWT cookie is available (no `__client` in the jar).
    private func connectWithSessionJWT(_ jwt: String) async {
        isConnecting = true
        connectError = nil
        let tempToken = "__session." + jwt
        do {
            // fetchSongs accepts an already-minted JWT when the client token starts with "__session."
            let (pageSongs, more) = try await fetchSongsWithSessionJWT(jwt, page: 0)
            if !SunoKeychain.save(token: tempToken) {
                connectError = T("No se pudo guardar la sesión en el Llavero de macOS.")
            }
            clientToken = tempToken
            account = SunoAccountInfo()
            songs = pageSongs
            hasMore = more
            didAutoLoad = true
            isConnecting = false
        } catch {
            isConnecting = false
            connectError = TF("No se pudo usar la sesión de Suno: %@. Prueba a pegar la cookie __client manualmente.", (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func fetchSongsWithSessionJWT(_ jwt: String, page: Int) async throws -> ([SunoSong], Bool) {
        try await SunoClient.fetchSongs(jwt: jwt, page: page)
    }
}

// MARK: - Suno sheet

struct SunoView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var suno: SunoAccountModel

    @State private var showManual = false
    @State private var manualToken = ""

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 13)
            Rectangle().fill(Theme.border).frame(height: 1)
            Group {
                if suno.isConnected {
                    connectedContent
                } else {
                    connectContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(width: 740, height: 670)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .onAppear { suno.ensureLoaded() }
        .sheet(isPresented: $suno.loginPresented) {
            SunoLoginSheet()
                .environmentObject(model)
                .environmentObject(suno)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x1B3247), Color(hex: 0x6E1B2A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 1))
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(Color(hex: 0xFDE68A))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Suno"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("Conexión opcional, no oficial y experimental con tu propia cuenta de Suno para traer tus canciones"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if suno.isConnected {
                HStack(spacing: 5) {
                    Circle().fill(Theme.green).frame(width: 7, height: 7)
                    Text(T("Conectado")).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Theme.green)
                }
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(Theme.green.opacity(0.12)))
                .overlay(Capsule().stroke(Theme.green.opacity(0.3), lineWidth: 1))
            }
        }
    }

    // MARK: Not connected

    private var connectContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(T("Conecta tu cuenta de Suno"))
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(T("Inicia sesión en Suno dentro de Songcarve. Cuando lo hagas, podrás ver tus canciones y añadirlas a tu biblioteca con un clic: se descargan, se analizan y aparecen con su rejilla de acordes y diagramas."))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button {
                            suno.connectError = nil
                            suno.loginPresented = true
                        } label: {
                            HStack(spacing: 7) {
                                if suno.isConnecting {
                                    ProgressView().controlSize(.small).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "person.crop.circle.badge.checkmark")
                                }
                                Text(suno.isConnecting ? T("Conectando…") : T("Iniciar sesión en Suno"))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(height: 40, corner: 11))
                        .disabled(suno.isConnecting)

                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) { showManual.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "key.fill")
                                Text(T(showManual ? "Ocultar cookie manual" : "Pegar cookie __client"))
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 40, corner: 11))
                        .disabled(suno.isConnecting)
                    }
                    .padding(.top, 2)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1))

                if let error = suno.connectError {
                    SunoErrorBanner(message: error)
                }

                if showManual {
                    manualConnectCard
                }

                SunoDisclaimerCard()
            }
            .padding(20)
        }
    }

    private var manualConnectCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(T("Conectar con la cookie de sesión"))
                .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(T("Si prefieres usar tu navegador: inicia sesión en suno.com, abre las herramientas de desarrollador (⌥⌘I) → pestaña Aplicación/Almacenamiento → Cookies → auth.suno.com, busca la cookie llamada __client y copia su valor. Pégalo aquí."))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField(T("__client=…  (o solo el valor)"), text: $manualToken)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelHi.opacity(0.7)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                    .onSubmit { connectManual() }
                Button(T("Pegar")) {
                    if let s = NSPasteboard.general.string(forType: .string) { manualToken = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .buttonStyle(SecondaryButtonStyle(height: 38, corner: 10))
                Button {
                    connectManual()
                } label: {
                    HStack(spacing: 6) {
                        if suno.isConnecting { ProgressView().controlSize(.small).scaleEffect(0.7) }
                        Text(T("Conectar"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 38, corner: 10))
                .disabled(manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || suno.isConnecting)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    private func connectManual() {
        let text = manualToken
        Task { await suno.connect(withRaw: text) }
    }

    // MARK: Connected

    private var connectedContent: some View {
        VStack(spacing: 0) {
            accountBar
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            if let error = suno.loadError {
                SunoErrorBanner(message: error)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            }
            Rectangle().fill(Theme.border).frame(height: 1)
            songsArea
        }
    }

    private var accountBar: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.accentSoft).frame(width: 38, height: 38)
                Image(systemName: "person.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.text)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(suno.account?.title ?? T("Cuenta de Suno conectada"))
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if let plan = suno.account?.plan, !plan.isEmpty {
                        InfoPill(icon: "star.fill", text: TF("Plan %@", plan), tint: Theme.violet)
                    }
                    if let credits = suno.account?.creditsLeft {
                        InfoPill(icon: "bolt.fill", text: TF("%d créditos", credits), tint: Theme.amber)
                    }
                    if suno.account?.plan == nil && suno.account?.creditsLeft == nil {
                        Text(T("Sesión guardada en tu Llavero"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.textFaint)
                    }
                }
            }
            Spacer(minLength: 6)
            Button {
                Task { await suno.refresh() }
            } label: {
                HStack(spacing: 6) {
                    if suno.isLoading {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(T("Actualizar"))
                }
            }
            .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
            .disabled(suno.isLoading)

            Button {
                suno.disconnect()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                    Text(T("Desconectar"))
                }
                .foregroundStyle(Theme.red.opacity(0.95))
            }
            .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
            .help(T("Cerrar la sesión de Suno guardada en este Mac"))
        }
    }

    @ViewBuilder private var songsArea: some View {
        if suno.isLoading && suno.songs.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                ProgressView().controlSize(.large).scaleEffect(1.05)
                Text(T("Cargando tus canciones de Suno…"))
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textDim)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if suno.songs.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "music.note.list")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                Text(suno.loadError == nil ? T("No se encontraron canciones en tu cuenta") : T("No se pudieron cargar tus canciones"))
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("Si tienes canciones en Suno pero no aparecen aquí, Suno puede haber cambiado su plataforma o la sesión no tiene permisos suficientes. También puedes descargarlas desde Suno (botón Download) y arrastrarlas a la ventana de Songcarve."))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
                    .fixedSize(horizontal: false, vertical: true)
                if suno.loadError != nil {
                    Button(T("Reintentar")) { Task { await suno.refresh() } }
                        .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                        .padding(.top, 2)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24)
        } else {
            ScrollView {
                LazyVStack(spacing: 5) {
                    HStack {
                        Text(suno.songs.count == 1 ? TF("%d canción en tu cuenta", 1) : TF("%d canciones en tu cuenta", suno.songs.count))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textDim)
                        Spacer()
                        Text(T("Pulsa «Añadir» para traerla a Songcarve"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.textFaint)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 3)
                    ForEach(suno.songs) { song in
                        SunoSongRow(song: song)
                    }
                    if suno.hasMore {
                        Button {
                            Task { await suno.loadMore() }
                        } label: {
                            HStack(spacing: 6) {
                                if suno.isLoading { ProgressView().controlSize(.small).scaleEffect(0.7) }
                                Text(suno.isLoading ? T("Cargando…") : T("Cargar más canciones"))
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                        .disabled(suno.isLoading)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(height: 1)
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                Text(T("Conexión no oficial: Suno no tiene API pública, así que Songcarve usa la sesión de tu propia cuenta como la web de Suno. El token se guarda solo en tu Llavero."))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(T("Cerrar")) { model.showSunoSheet = false }
                    .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
        }
    }
}

// MARK: - Song row

struct SunoSongRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var suno: SunoAccountModel
    let song: SunoSong

    @State private var hover = false

    private var state: ImportState? { suno.imports[song.id] }

    private var metaLine: String {
        var parts: [String] = [song.artist]
        if song.duration > 0 { parts.append(formatTime(song.duration)) }
        if let model = song.modelName, !model.isEmpty { parts.append(model.uppercased()) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            RemoteThumbnail(url: song.imageURL, width: 54, height: 54, corner: 10, iconSize: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(metaLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                if let tags = song.tags, !tags.isEmpty {
                    Text(tags)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                }
                if case .failed(let message) = state?.phase {
                    Text(message)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.red.opacity(0.95))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 6)
            trailingControl
                .frame(width: 128, alignment: .trailing)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hover ? 0.05 : 0.022))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
        .onHover { hover = $0 }
    }

    @ViewBuilder private var trailingControl: some View {
        if let state {
            switch state.phase {
            case .working:
                VStack(alignment: .trailing, spacing: 4) {
                    Text(state.stage)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    HStack(spacing: 5) {
                        ProgressView(value: max(0.03, min(1, state.progress)))
                            .progressViewStyle(.linear)
                            .tint(Theme.violet)
                            .frame(width: 82)
                        Text("\(Int((state.progress * 100).rounded()))%")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.cyan)
                            .monospacedDigit()
                            .frame(width: 30, alignment: .trailing)
                    }
                }
            case .failed:
                Button {
                    model.importSunoSong(song)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(T("Reintentar"))
                    }
                }
                .buttonStyle(SmallActionButtonStyle(kind: .neutral))
            case .added:
                Button {
                    model.openSunoAddedSong(state.songID)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(T("Abrir"))
                    }
                }
                .buttonStyle(SmallActionButtonStyle(kind: .success))
                .help(T("Ya está en tu biblioteca: abrir la canción"))
            }
        } else {
            Button {
                model.importSunoSong(song)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(T("Añadir"))
                }
            }
            .buttonStyle(SmallActionButtonStyle(kind: .accent))
            .help(T("Descargar esta canción de Suno, analizarla y añadirla a tu biblioteca"))
        }
    }
}

// MARK: - Shared cards

struct SunoErrorBanner: View {
    let message: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.amber)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.amber.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.amber.opacity(0.28), lineWidth: 1))
    }
}

struct SunoDisclaimerCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.green)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(T("Conexión experimental y privada"))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("Suno no ofrece una API pública, así que Songcarve usa la misma sesión que la web de Suno. Tu token se guarda solo en el Llavero de este Mac y solo se envía a Suno/Clerk; nunca pasa por servidores nuestros. Si Suno cambia su plataforma, la conexión podría fallar: en ese caso descarga tus canciones desde Suno (botón Download) y arrástralas a Songcarve."))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.green.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.green.opacity(0.22), lineWidth: 1))
    }
}

// MARK: - Embedded login web view

struct SunoLoginSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var suno: SunoAccountModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(T("Inicia sesión en Suno"))
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(T("Cuando ya estés dentro de tu cuenta, pulsa «Ya inicié sesión». La sesión se guardará en tu Llavero."))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button(T("Cancelar")) {
                    suno.loginPresented = false
                }
                .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                Button {
                    suno.finishWebLogin()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                        Text(T("Ya inicié sesión"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 32, corner: 9))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.panel)
            Rectangle().fill(Theme.border).frame(height: 1)
            SunoLoginWebView(url: URL(string: "https://suno.com")!)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 1000, height: 730)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }
}

struct SunoLoginWebView: NSViewRepresentable {
    let url: URL

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {}
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {}
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
