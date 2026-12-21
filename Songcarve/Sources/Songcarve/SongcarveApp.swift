import SwiftUI
import AppKit
import SongcarveCore

@main
struct SongcarveApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var loc = LanguageStore.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .id(loc.language)
                .frame(minWidth: 1120, minHeight: 720)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 880)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(T("Acerca de Songcarve")) {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Songcarve",
                        .applicationVersion: AppConfig.version,
                        .version: "",
                        .credits: NSAttributedString(string: "by Tarsis Tools\n\(AppConfig.companyWebsite)", attributes: [.font: NSFont.systemFont(ofSize: 11)]),
                    ])
                }
                Button(T("Buscar actualizaciones…")) {
                    UpdaterController.shared.checkForUpdates()
                }
            }
            CommandGroup(replacing: .newItem) {
                Button(T("Añadir archivos…")) { model.showFileImporter = true }
                    .keyboardShortcut("o", modifiers: .command)
                Button(T("Añadir desde enlace…")) { model.openLinkSheet() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button(T("Buscar canciones…")) { model.openSearchSheet() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button(T("Conectar con Suno…")) { model.openSunoSheet() }
            }
            CommandMenu(Text(T("Reproducción"))) {
                Button(T(model.player.isPlaying ? "Pausar" : "Reproducir")) { model.togglePlay() }
                    .keyboardShortcut("p", modifiers: .command)
                Divider()
                Button(T("Compás anterior")) { model.stepBar(-1) }
                    .keyboardShortcut("[", modifiers: .command)
                Button(T("Compás siguiente")) { model.stepBar(1) }
                    .keyboardShortcut("]", modifiers: .command)
                Divider()
                Button(T(model.loopRange == nil ? "Repetir el compás actual" : "Quitar la repetición")) { model.toggleLoop() }
                    .keyboardShortcut("l", modifiers: .command)
                Toggle(T("Contar un compás antes de empezar"), isOn: $model.countInEnabled)
                    .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button(T(model.selectedSong?.stems == nil ? "Separar pistas con IA (voces, batería, bajo, otros)" : "Eliminar pistas separadas")) {
                    if let song = model.selectedSong {
                        if song.stems == nil { model.startStemSeparation(song.id) } else { model.removeStems(song.id) }
                    }
                }
                .keyboardShortcut("b", modifiers: .command)
                Divider()
                Button(T("Subir un semitono")) { model.transpose(by: 1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button(T("Bajar un semitono")) { model.transpose(by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button(T("Modo edición de acordes")) { model.editMode.toggle() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                Divider()
                Button(T("Velocidad normal (1.00×)")) { model.setRate(1.0) }
                    .keyboardShortcut("0", modifiers: .command)
                Button(T("Más lento (−0.05×)")) { model.setRate(model.player.rate - 0.05) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                Button(T("Más rápido (+0.05×)")) { model.setRate(model.player.rate + 0.05) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .importExport) {
                Button(T("Exportar hoja de acordes (PDF)…")) { model.exportPDF() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(model.selectedSong == nil)
                Button(T("Exportar acordes (MIDI)…")) { model.exportMIDI() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(model.selectedSong == nil)
                Button(T("Copiar progresión")) { model.copyProgression() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                    .disabled(model.selectedSong == nil)
                Divider()
                Button(T("Re-analizar canción")) {
                    if let id = model.selectedSongID { model.reanalyze(id) }
                }
                .disabled(model.selectedSong == nil)
            }
            CommandGroup(replacing: .help) {
                Button(T("Atajos de teclado")) { model.showToast(T("Espacio: reproducir · ←/→: compás · L: bucle · clic en un tiempo: ir")) }
                Divider()
                Button(T("Política de privacidad")) { openLegal("PrivacyPolicy") }
                Button(T("Contrato de licencia (EULA)")) { openLegal("EULA") }
                Button(T("Licencias de terceros")) { openLegal("ThirdPartyNotices") }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .id(loc.language)
        }
    }

    private func openLegal(_ name: String) {
        if let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "Legal") {
            NSWorkspace.shared.open(url)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = ProcessInfo.processInfo.environment
        let automation = env["SONGCARVE_DISABLE_UPDATER"] != nil
            || env["SONGCARVE_SNAPSHOT_DIR"] != nil
            || env["SONGCARVE_WINDOW_SNAPSHOT_DIR"] != nil
        if !automation {
            _ = UpdaterController.shared
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
