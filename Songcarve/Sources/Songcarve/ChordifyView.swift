import SwiftUI
import AppKit
import SongcarveCore

// MARK: - Chordify import state

@MainActor
final class ChordifyImportModel: ObservableObject {
    let client: any ChordifyImporting

    @Published var username = ""
    @Published var password = ""
    @Published var termsAccepted = false
    @Published var session: ChordifySession?
    @Published var songs: [ChordifyProfileSong] = []
    @Published var selectedSongIDs: Set<String> = []
    @Published var imports: [String: ImportState] = [:]
    @Published var isSigningIn = false
    @Published var isLoadingSongs = false
    @Published var isImporting = false
    @Published var error: String?

    init(client: any ChordifyImporting = ChordifyUnavailableClient()) {
        self.client = client
    }

    var isSignedIn: Bool { session != nil }

    func signIn() async {
        guard termsAccepted else {
            error = ChordifyImportError.termsNotAccepted.errorDescription
            return
        }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = password
        guard !user.isEmpty, !pass.isEmpty else {
            error = T("Escribe tu usuario o correo y tu contraseña de Chordify.")
            return
        }
        guard !isSigningIn else { return }
        isSigningIn = true
        error = nil
        do {
            let newSession = try await client.signIn(username: user, password: pass, termsAccepted: termsAccepted)
            session = newSession
            // Never keep the password around after a successful sign-in.
            password = ""
            await loadProfile()
        } catch {
            self.error = errorDescription(error)
        }
        isSigningIn = false
    }

    func loadProfile() async {
        guard let session, !isLoadingSongs else { return }
        isLoadingSongs = true
        error = nil
        do {
            let list = try await client.profileSongs(session: session)
            songs = list
            selectedSongIDs = Set(list.map { $0.id })
        } catch {
            handleError(error)
        }
        isLoadingSongs = false
    }

    func signOut() {
        session = nil
        password = ""
        songs = []
        selectedSongIDs = []
        imports = [:]
        error = nil
    }

    func toggleSelection(_ id: String) {
        if selectedSongIDs.contains(id) { selectedSongIDs.remove(id) } else { selectedSongIDs.insert(id) }
    }

    func setAllSelected(_ selected: Bool) {
        selectedSongIDs = selected ? Set(songs.map { $0.id }) : []
    }

    func importSelected(into model: AppModel, all: Bool) {
        guard let session else {
            error = ChordifyImportError.sessionExpired.errorDescription
            return
        }
        let targets = all ? songs : songs.filter { selectedSongIDs.contains($0.id) }
        guard !targets.isEmpty else {
            error = T("Selecciona al menos una canción para importar.")
            return
        }
        guard !isImporting else { return }
        isImporting = true
        error = nil
        Task { [weak self] in
            guard let self else { return }
            for entry in targets {
                if case .working = self.imports[entry.id]?.phase { continue }
                if case .added = self.imports[entry.id]?.phase { continue }
                self.imports[entry.id] = ImportState(stage: T("En cola…"), progress: 0.01, phase: .working, songID: nil)
                do {
                    let imported = try await model.importChordifySong(entry, session: session, client: self.client) { [weak self] stage, progress in
                        guard let self, var state = self.imports[entry.id], case .working = state.phase else { return }
                        state.stage = stage
                        state.progress = max(state.progress, min(1, progress))
                        self.imports[entry.id] = state
                    }
                    self.imports[entry.id] = ImportState(stage: T("Añadida · analizando…"), progress: 1, phase: .added, songID: imported.id)
                    model.showToast(TF("«%@» añadida · analizando…", imported.title))
                } catch {
                    let message = errorDescription(error)
                    self.imports[entry.id] = ImportState(stage: T("Error"), progress: 0, phase: .failed(message), songID: nil)
                    if let chordifyError = error as? ChordifyImportError, chordifyError == .sessionExpired {
                        self.error = message
                        self.session = nil
                        self.password = ""
                        break
                    }
                }
            }
            self.isImporting = false
        }
    }

    private func handleError(_ error: Error) {
        if let chordifyError = error as? ChordifyImportError, chordifyError == .sessionExpired {
            session = nil
            password = ""
        }
        self.error = errorDescription(error)
    }

    private func errorDescription(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

// MARK: - Chordify sheet

struct ChordifyImportView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var chordify: ChordifyImportModel
    @Environment(\.dismiss) private var dismiss
    @State private var manualURL = ""

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
            Rectangle().fill(Theme.border).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    termsNotice
                    if let error = chordify.error {
                        errorBanner(error)
                    }
                    if chordify.isSignedIn {
                        profileContent
                    } else {
                        loginForm
                    }
                    manualFallback
                }
                .padding(20)
            }
            footer
        }
        .frame(width: 740, height: 680)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x2E6F6A), Color(hex: 0x153E4A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                Image(systemName: "music.note.list")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(Theme.paper)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Importar desde Chordify"))
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("Acceso experimental a tu perfil de Chordify con aviso de términos y alternativa manual"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
            }
            Spacer()
            if chordify.isSignedIn {
                Button(T("Cerrar sesión")) { chordify.signOut() }
                    .buttonStyle(SecondaryButtonStyle(height: 30, corner: 8))
            }
        }
    }

    // MARK: Terms & errors

    private var termsNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.amber)
                    .font(.system(size: 12, weight: .bold))
                    .padding(.top, 1)
                Text(T("Chordify no ofrece una API pública oficial y estable en esta versión. No se han incrustado credenciales ni se envían contraseñas a Tarsis Tools. Si usas un adaptador autorizado, tus credenciales se usan solo en memoria y nunca se escriben en logs. Puedes importar canciones manualmente por enlace o archivo."))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                chordify.termsAccepted.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: chordify.termsAccepted ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(chordify.termsAccepted ? Theme.cyan : Theme.textDim)
                    Text(T("Acepto los términos de uso de Chordify y uso esta función bajo mi responsabilidad."))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.amber.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.amber.opacity(0.30), lineWidth: 1))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(Theme.red)
                .font(.system(size: 12, weight: .bold))
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.red.opacity(0.95))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.red.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.red.opacity(0.32), lineWidth: 1))
    }

    // MARK: Login

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: T("Iniciar sesión en Chordify"))
            HStack(spacing: 8) {
                TextField(T("Usuario o correo de Chordify"), text: $chordify.username)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                    .textContentType(.username)
                SecureField(T("Contraseña"), text: $chordify.password)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .frame(width: 210, height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                    .textContentType(.password)
                    .onSubmit { Task { await chordify.signIn() } }
                Button {
                    Task { await chordify.signIn() }
                } label: {
                    HStack(spacing: 6) {
                        if chordify.isSigningIn {
                            ProgressView().controlSize(.small).scaleEffect(0.75)
                        }
                        Text(chordify.isSigningIn ? T("Iniciando sesión…") : T("Iniciar sesión"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 38, corner: 10))
                .disabled(chordify.isSigningIn || !chordify.termsAccepted || chordify.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chordify.password.isEmpty)
            }
            Text(T("La contraseña solo se envía al cliente de Chordify en memoria; no se guarda en preferencias, biblioteca ni logs. Si Chordify pide 2FA, CAPTCHA o bloquea el acceso, la app te lo indicará y podrás usar la importación manual."))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.brass.opacity(0.22), lineWidth: 1))
    }

    // MARK: Profile songs

    private var profileContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SectionLabel(text: T("Canciones de tu perfil"))
                if chordify.isLoadingSongs {
                    ProgressView().controlSize(.small).scaleEffect(0.75)
                } else {
                    Text("\(chordify.songs.count)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                Spacer()
                Button(T("Actualizar")) { Task { await chordify.loadProfile() } }
                    .buttonStyle(SecondaryButtonStyle(height: 28, corner: 8))
                    .disabled(chordify.isLoadingSongs || chordify.isImporting)
                Button(T(chordify.selectedSongIDs.count == chordify.songs.count && !chordify.songs.isEmpty ? "Quitar selección" : "Seleccionar todas")) {
                    chordify.setAllSelected(chordify.selectedSongIDs.count != chordify.songs.count)
                }
                .buttonStyle(SecondaryButtonStyle(height: 28, corner: 8))
                .disabled(chordify.songs.isEmpty || chordify.isImporting)
            }
            if chordify.songs.isEmpty && !chordify.isLoadingSongs {
                Text(T("No hay canciones en el perfil o no se han podido listar."))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 4) {
                    ForEach(chordify.songs) { song in
                        chordifyRow(song)
                    }
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(T("Importar seleccionadas")) { chordify.importSelected(into: model, all: false) }
                    .buttonStyle(SecondaryButtonStyle(height: 34, corner: 9))
                    .disabled(chordify.selectedSongIDs.isEmpty || chordify.isImporting || chordify.songs.isEmpty)
                Button(T("Descargar todas")) { chordify.importSelected(into: model, all: true) }
                    .buttonStyle(PrimaryButtonStyle(height: 34, corner: 9))
                    .disabled(chordify.songs.isEmpty || chordify.isImporting)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.brass.opacity(0.22), lineWidth: 1))
    }

    private func chordifyRow(_ song: ChordifyProfileSong) -> some View {
        let selected = chordify.selectedSongIDs.contains(song.id)
        let state = chordify.imports[song.id]
        return HStack(spacing: 9) {
            Button {
                chordify.toggleSelection(song.id)
            } label: {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(selected ? Theme.cyan : Theme.textFaint)
            }
            .buttonStyle(.plain)
            .disabled(chordify.isImporting)
            RemoteThumbnail(url: song.artworkURL, width: 54, height: 34, corner: 6, iconSize: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(song.artist)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                if case .failed(let message) = state?.phase {
                    Text(message)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.red.opacity(0.95))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if let state {
                switch state.phase {
                case .working:
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(state.stage)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.textDim)
                            .lineLimit(1)
                        ProgressView(value: max(0.03, min(1, state.progress)))
                            .progressViewStyle(.linear)
                            .tint(Theme.violet)
                            .frame(width: 76)
                    }
                case .added:
                    Button(T("Abrir")) { model.openAddedSong(state.songID) }
                        .buttonStyle(SmallActionButtonStyle(kind: .success))
                case .failed:
                    EmptyView()
                }
            } else {
                Text(formatTime(song.duration))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(selected ? 0.045 : 0.02)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    // MARK: Manual fallback

    private var manualFallback: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: T("Importación manual (siempre disponible)"))
            Text(T("Si el acceso automático no está disponible o falla, pega aquí el enlace de una canción de Chordify, YouTube, SoundCloud o un audio directo y se abrirá el importador normal de enlaces."))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField(T("https://…"), text: $manualURL)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                    .onSubmit { openManualURL() }
                Button(T("Importar enlace")) { openManualURL() }
                    .buttonStyle(SecondaryButtonStyle(height: 34, corner: 9))
                    .disabled(manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.border, lineWidth: 1))
    }

    private func openManualURL() {
        let text = manualURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LinkImporter.looksLikeURL(text) else {
            chordify.error = T("Escribe un enlace completo que empiece por http:// o https://.")
            return
        }
        model.openLinkSheetFromSearch(prefill: text)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(height: 1)
            HStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textFaint)
                Text(T("Integración desacoplada: sin API oficial documentada, no se inventan endpoints ni se almacenan credenciales."))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(2)
                Spacer(minLength: 6)
                Button(T("Cerrar")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
        }
    }
}
