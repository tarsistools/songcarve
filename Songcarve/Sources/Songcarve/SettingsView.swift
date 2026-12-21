import SwiftUI
import AppKit
import SongcarveCore

// MARK: - Legal documents

enum LegalDoc: String, CaseIterable, Identifiable {
    case eula = "EULA"
    case privacy = "PrivacyPolicy"
    case terms = "TermsOfSale"
    case thirdParty = "ThirdPartyNotices"

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .eula: return "Contrato de licencia de usuario final (EULA)"
        case .privacy: return "Política de privacidad"
        case .terms: return "Términos de venta y reembolsos"
        case .thirdParty: return "Licencias de terceros"
        }
    }

    var shortTitleKey: String {
        switch self {
        case .eula: return "EULA"
        case .privacy: return "Privacidad"
        case .terms: return "Ventas y reembolsos"
        case .thirdParty: return "Terceros"
        }
    }

    var icon: String {
        switch self {
        case .eula: return "doc.text.fill"
        case .privacy: return "hand.raised.fill"
        case .terms: return "creditcard.fill"
        case .thirdParty: return "shippingbox.fill"
        }
    }

    func loadText() -> String {
        let fm = FileManager.default
        if let dir = ProcessInfo.processInfo.environment["SONGCARVE_LEGAL_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("\(rawValue).md")
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        if let url = Bundle.main.url(forResource: rawValue, withExtension: "md", subdirectory: "Legal"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return T("No se encontró el documento legal en el paquete de la app.")
    }
}

struct LegalViewerSheet: View {
    let doc: LegalDoc
    @Environment(\.dismiss) private var dismiss

    private var attributed: AttributedString {
        let text = doc.loadText()
        if let attr = try? AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return attr
        }
        return AttributedString(text)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: doc.icon).foregroundStyle(Theme.brassBright)
                Text(T(doc.titleKey))
                    .font(.decoDisplay(18))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button(T("Cerrar")) { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(Theme.panelHi)
            Rectangle().fill(Theme.border).frame(height: 1)
            ScrollView {
                Text(attributed)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(Theme.panel)
        }
        .frame(width: 720, height: 620)
        .preferredColorScheme(.dark)
    }
}

// MARK: - License activation card (Polar License Keys + 60-second free preview)

struct LicenseActivationCard: View {
    @EnvironmentObject var model: AppModel
    @State private var keyInput = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var isActivating = false
    @State private var isDeactivating = false

    private var status: LicenseStatus { model.licenseStatus }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusView
            if let notice = model.licenseNotice {
                noticeView(notice)
            }
            if let message {
                messageView(message)
            }
            Rectangle().fill(Theme.border).frame(height: 1)
            if !model.isLicensed {
                VStack(alignment: .leading, spacing: 6) {
                    Text(T("¿Ya tienes una licencia?"))
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    HStack(spacing: 8) {
                        TextField(T("Pega aquí tu clave de licencia (SC-…)"), text: $keyInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panelHi.opacity(0.75)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.borderHi, lineWidth: 1))
                            .onSubmit { activate() }
                        Button(isActivating ? T("Activando…") : T("Activar")) { activate() }
                            .buttonStyle(PrimaryButtonStyle(height: 36, corner: 10))
                            .disabled(isActivating || keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: AppConfig.purchaseURL) { NSWorkspace.shared.open(url) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "creditcard.fill")
                        Text(T("Comprar licencia (pago único)"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(height: 38, corner: 10))
                Text(T("Pago único · licencia perpetua · sin suscripción · impuestos gestionados por Polar (Merchant of Record)"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(T("La app activa y valida tu clave contra Polar (api.polar.sh). La clave y el identificador de activación se guardan en el Llavero de macOS, nunca en texto plano ni en servidores de Tarsis Tools. Sin conexión se permite un periodo de gracia de 14 días desde la última validación."))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
            Text(T("Puedes usar tu licencia en hasta 2 Macs y desactivar este Mac cuando quieras."))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
            Text(TF("¿Dudas con tu licencia? Escribe a %@.", AppConfig.supportEmail))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .textSelection(.enabled)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.brass.opacity(0.25), lineWidth: 1))
    }

    @ViewBuilder private var statusView: some View {
        switch status {
        case .licensed(let info):
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle().fill(Theme.green.opacity(0.16)).frame(width: 46, height: 46)
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.green)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(T("Licencia activada"))
                        .font(.decoDisplay(19))
                        .foregroundStyle(Theme.text)
                    Text(info.email.isEmpty ? T("Cliente de Polar") : info.email)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                Button(isDeactivating ? T("Desactivando…") : T("Desactivar este Mac")) { deactivate() }
                    .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    .disabled(isDeactivating)
            }
        case .unlicensed:
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    if model.previewRemainingWholeSeconds > 0 {
                        InfoPill(icon: "hourglass", text: TF("Vista previa · %d s", model.previewRemainingWholeSeconds), tint: Theme.amber)
                    } else {
                        InfoPill(icon: "lock.fill", text: T("Vista previa agotada"), tint: Theme.red)
                    }
                }
                if model.previewRemainingWholeSeconds > 0 {
                    Text(TF("Reproducción gratuita: hasta %d segundos acumulados de audio. Cuando se agoten, la reproducción se bloquea hasta activar una licencia; la biblioteca, el análisis y los ajustes siguen disponibles.", AppConfig.previewSeconds))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(TF("Has agotado la vista previa gratuita de %d segundos. Activa una licencia para volver a reproducir sin límites; tu biblioteca y tus ajustes están intactos.", AppConfig.previewSeconds))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func noticeView(_ notice: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.amber)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.top, 1)
                Text(notice)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if LicenseManager.hasStoredCredentials && (!model.isLicensed || model.isOfflineGraceActive) {
                Button(model.licenseIsValidating ? T("Revalidando…") : T("Revalidar licencia")) {
                    model.validateLicenseIfNeeded(force: true)
                }
                .buttonStyle(SecondaryButtonStyle(height: 30, corner: 8))
                .disabled(model.licenseIsValidating)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.amber.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.amber.opacity(0.30), lineWidth: 1))
    }

    private func messageView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                .foregroundStyle(messageIsError ? Theme.amber : Theme.green)
                .font(.system(size: 11, weight: .bold))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(messageIsError ? Theme.amber : Theme.green)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func activate() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !isActivating else { return }
        isActivating = true
        message = nil
        Task {
            do {
                let info = try await model.activateLicense(key)
                keyInput = ""
                let target = info.email.isEmpty ? T("este Mac") : info.email
                message = TF("¡Gracias! Licencia activada para %@.", target)
                messageIsError = false
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                messageIsError = true
            }
            isActivating = false
        }
    }

    private func deactivate() {
        guard !isDeactivating else { return }
        isDeactivating = true
        message = nil
        Task {
            do {
                try await model.deactivateLicense()
                message = T("Licencia desactivada en este Mac. La activación se ha liberado en Polar.")
                messageIsError = false
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                messageIsError = true
            }
            isDeactivating = false
        }
    }
}

// MARK: - Settings window

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, library, license, about
    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .general: return "General"
        case .library: return "Biblioteca"
        case .license: return "Licencia"
        case .about: return "Acerca de"
        }
    }

    var icon: String {
        switch self {
        case .general: return "globe"
        case .library: return "folder.fill"
        case .license: return "key.fill"
        case .about: return "info.circle.fill"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var loc = LanguageStore.shared
    @AppStorage("songcarve.portable") private var portable = false
    @AppStorage("songcarve.libraryPath") private var customLibraryPath = ""
    @State private var tab: SettingsTab
    @State private var legalDoc: LegalDoc?
    @State private var libraryNote: String?
    @State private var copiedPath = false

    init(initialTab: SettingsTab = .general) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            Rectangle().fill(Theme.border).frame(height: 1)
            ScrollView {
                Group {
                    switch tab {
                    case .general: generalTab
                    case .library: libraryTab
                    case .license: licenseTab
                    case .about: aboutTab
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 700, height: 590)
        .background(Theme.panel)
        .preferredColorScheme(.dark)
        .sheet(item: $legalDoc) { doc in LegalViewerSheet(doc: doc) }
        .onAppear { applyRequestedTab() }
        .onChange(of: model.settingsTabRequestID) { _, _ in applyRequestedTab() }
    }

    private func applyRequestedTab() {
        if let requested = model.settingsTabRequest {
            tab = requested
            model.settingsTabRequest = nil
        }
    }

    // MARK: Header & tabs

    private var header: some View {
        HStack(spacing: 12) {
            RoundelEmblem(size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("SONGCARVE")
                    .font(.decoLabel(17, weight: .bold))
                    .tracking(2.5)
                    .foregroundStyle(Theme.text)
                Text(T("Ajustes · by Tarsis Tools"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.brassBright.opacity(0.9))
            }
            Spacer()
            switch model.licenseStatus {
            case .licensed:
                InfoPill(icon: "checkmark.seal.fill", text: T("Licencia activada"), tint: Theme.green)
            case .unlicensed:
                if model.previewRemainingWholeSeconds > 0 {
                    InfoPill(icon: "hourglass", text: TF("Vista previa · %d s", model.previewRemainingWholeSeconds), tint: Theme.amber)
                } else {
                    InfoPill(icon: "lock.fill", text: T("Vista previa agotada"), tint: Theme.red)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(SettingsTab.allCases) { item in
                let selected = tab == item
                Button {
                    tab = item
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon).font(.system(size: 11, weight: .bold))
                        Text(T(item.titleKey)).font(.decoBody(12.5, weight: .semibold))
                    }
                    .foregroundStyle(selected ? Theme.paper : Theme.textDim)
                    .padding(.horizontal, 13)
                    .frame(height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.05)))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(selected ? Theme.brass.opacity(0.55) : Theme.brass.opacity(0.2), lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.brass.opacity(0.22), lineWidth: 1))
    }

    // MARK: General (language)

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: T("Idioma de la interfaz"))
                    Text(T("Elige el idioma de Songcarve. El cambio se aplica al instante."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(AppLanguage.allCases) { language in
                            let selected = loc.language == language
                            Button {
                                loc.language = language
                            } label: {
                                HStack(spacing: 8) {
                                    Text(language.flag).font(.system(size: 17))
                                    Text(language.nativeName)
                                        .font(.decoBody(13, weight: .semibold))
                                        .foregroundStyle(selected ? Theme.paper : Theme.text.opacity(0.9))
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.brassBright).font(.system(size: 13))
                                    }
                                }
                                .padding(.horizontal, 11)
                                .frame(height: 40)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.045)))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? Theme.brass.opacity(0.6) : Theme.brass.opacity(0.18), lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            card {
                GlobalSyncOffsetCard()
            }
            card {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: T("Atajos de teclado"))
                    Text(T("Espacio: reproducir o pausar · ←/→: compás anterior/siguiente · ↑/↓: subir o bajar un semitono · L: repetir el compás actual"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(T("⌘B: separar pistas con IA o eliminar las pistas separadas · ⌘O: añadir archivos · ⇧⌘L: añadir desde enlace · ⇧⌘F: buscar canciones · ⌘, : Ajustes"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Library (portable mode)

    private var effectiveLibraryPath: String {
        if let env = ProcessInfo.processInfo.environment["SONGCARVE_LIBRARY_DIR"] ?? ProcessInfo.processInfo.environment["CHORDLINER_LIBRARY_DIR"] ?? ProcessInfo.processInfo.environment["ACORDATE_LIBRARY_DIR"], !env.isEmpty { return env }
        if !customLibraryPath.isEmpty { return customLibraryPath }
        if portable, let url = LibraryStore.portableLibraryURL() { return url.path }
        return LibraryStore.defaultBaseURL().path
    }

    private var libraryTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: T("Ubicación actual de la biblioteca"))
                    Text(effectiveLibraryPath)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(T("Abrir en Finder")) {
                            model.store.ensureDirectories()
                            NSWorkspace.shared.activateFileViewerSelecting([model.store.baseURL])
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                        Button(copiedPath ? T("Ruta copiada") : T("Copiar ruta")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(effectiveLibraryPath, forType: .string)
                            copiedPath = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedPath = false }
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    }
                }
            }
            card {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: T("Modo portátil"))
                    Text(T("Guarda tu biblioteca en una carpeta «Songcarve Library» junto a la app, para llevarte Songcarve y tus canciones en un USB o disco externo. La app es un único .app autónomo: no necesita instalador."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(T("Usar carpeta predeterminada")) {
                            portable = false
                            customLibraryPath = ""
                            libraryNote = T("Ubicación cambiada. Reinicia Songcarve para aplicar el cambio.")
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                        Button(T("Modo portátil (junto a la app)")) {
                            portable = true
                            customLibraryPath = ""
                            if LibraryStore.portableLibraryURL() != nil {
                                libraryNote = T("Modo portátil activado. Reinicia Songcarve para aplicar el cambio.")
                            } else {
                                portable = false
                                libraryNote = T("No se pudo crear la carpeta junto a la app (¿está en una ubicación de solo lectura?). Mueve Songcarve.app a una carpeta con permisos de escritura.")
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                        Button(T("Elegir carpeta…")) {
                            chooseLibraryFolder()
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 34, corner: 10))
                    }
                }
            }
            if let libraryNote {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Theme.brassBright).font(.system(size: 12, weight: .bold)).padding(.top, 1)
                    Text(libraryNote)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.brass.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.brass.opacity(0.3), lineWidth: 1))
            }
            Text(T("La biblioteca contiene library.json, las canciones, las portadas y las pistas separadas. Nada se sube a Internet; puedes copiar o mover esa carpeta libremente."))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseLibraryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = T("Elegir carpeta")
        panel.message = T("Elige la carpeta donde quieres guardar tu biblioteca de Songcarve")
        if panel.runModal() == .OK, let url = panel.url {
            portable = false
            customLibraryPath = url.appendingPathComponent("Songcarve Library", isDirectory: true).path
            libraryNote = T("Ubicación cambiada. Reinicia Songcarve para aplicar el cambio.")
        }
    }

    // MARK: License

    private var licenseTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            LicenseActivationCard()
            card {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: T("Documentos legales"))
                    Text(T("Consulta el contrato de licencia, la política de privacidad, los términos de venta y las licencias de componentes de terceros."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(LegalDoc.allCases) { doc in
                            Button {
                                legalDoc = doc
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: doc.icon).font(.system(size: 10, weight: .bold))
                                    Text(T(doc.shortTitleKey))
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                        }
                    }
                }
            }
        }
    }

    // MARK: About

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                HStack(alignment: .center, spacing: 16) {
                    RoundelEmblem(size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Songcarve \(AppConfig.version)")
                            .font(.decoDisplay(24))
                            .foregroundStyle(Theme.text)
                        Text(T("Acordes, pistas IA y práctica de cualquier canción · by Tarsis Tools"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textDim)
                        Text(T("© 2026 Tarsis Tools. Todos los derechos reservados."))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.textFaint)
                    }
                }
            }
            card {
                VStack(alignment: .leading, spacing: 7) {
                    SectionLabel(text: T("Créditos y tecnología"))
                    Text(T("Reconocimiento de acordes, tempo y tonalidad: motor propio en Swift con Accelerate y vDSP. Separación de pistas: Spleeter (Deezer Research) convertido a Core ML con swift-spleeter de Kiichi Ito (MIT). Reproductor: AVAudioEngine con AVAudioUnitTimePitch. Búsqueda e importación de enlaces: yt-dlp (herramienta externa opcional)."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            card {
                VStack(alignment: .leading, spacing: 7) {
                    SectionLabel(text: T("Soporte"))
                    Text(TF("¿Dudas o problemas? Escríbenos a %@ o visita %@.", AppConfig.supportEmail, AppConfig.companyWebsite))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(T("Abrir web de Tarsis Tools")) {
                            if let url = URL(string: AppConfig.companyWebsite) { NSWorkspace.shared.open(url) }
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                        Button(T("Buscar actualizaciones…")) {
                            UpdaterController.shared.checkForUpdates()
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                        Button(T("Copiar email de soporte")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(AppConfig.supportEmail, forType: .string)
                            model.showToast(T("Email copiado"))
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 32, corner: 9))
                    }
                }
            }
        }
    }
}
