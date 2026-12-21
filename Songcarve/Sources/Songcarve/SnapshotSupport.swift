import SwiftUI
import AppKit
import SongcarveCore

/// Development helper: when SONGCARVE_SNAPSHOT_DIR is set, renders the main UI states with ImageRenderer
/// to PNG files so the layout can be inspected without screen-recording permissions.
@MainActor
enum SnapshotSupport {
    private static var didRun = false

    static func runIfRequested(model: AppModel) {
        guard let dirPath = ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_DIR"], !dirPath.isEmpty else { return }
        guard !didRun else { return }
        didRun = true
        let dir = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            let songs = model.songs.sorted { $0.dateAdded > $1.dateAdded }
            var variants: [(name: String, mode: ViewMode, song: Song?, instrument: Instrument)] = []
            if let first = songs.first {
                variants.append(("01_grid_\(slug(first.title))", .grid, first, .guitar))
                variants.append(("02_diagrams_guitar_\(slug(first.title))", .diagrams, first, .guitar))
            }
            if songs.count > 1 {
                variants.append(("03_grid_\(slug(songs[1].title))", .grid, songs[1], .guitar))
                variants.append(("04_diagrams_piano_\(slug(songs[1].title))", .diagrams, songs[1], .piano))
            }
            if songs.count > 2 {
                variants.append(("05_diagrams_uke_\(slug(songs[2].title))", .diagrams, songs[2], .ukulele))
            }
            if songs.count > 3 {
                variants.append(("06_diagrams_mandolin_\(slug(songs[3].title))", .diagrams, songs[3], .mandolin))
            }
            for v in variants {
                if let song = v.song { model.selectSong(song.id) }
                model.viewMode = v.mode
                model.instrument = v.instrument
                renderToPNG(model: model, name: v.name, dir: dir, size: CGSize(width: 1400, height: 880))
            }
            // Empty-library state.
            let emptyModel = AppModel(store: LibraryStore(baseURL: dir.appendingPathComponent("empty-library", isDirectory: true)), startQueue: false)
            model.viewMode = .grid
            renderToPNG(model: emptyModel, name: "07_empty_state", dir: dir, size: CGSize(width: 1400, height: 880))

            // Link sheet (standalone view rendering).
            if let nsImage = renderImage(AnyView(AddByLinkView().environmentObject(model).frame(width: 570).fixedSize(horizontal: false, vertical: true)), scale: 1) {
                save(nsImage, name: "08_link_sheet", dir: dir)
            }
            if ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_EXIT"] != nil {
                NSApp.terminate(nil)
            }
        }
    }

    /// Development helper: import a link end-to-end and write the outcome to SONGCARVE_TEST_OUT.
    static func runLinkImportTestIfRequested(model: AppModel) {
        guard let raw = ProcessInfo.processInfo.environment["SONGCARVE_TEST_LINK_URL"], !raw.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            model.startLinkImport(raw)
            for _ in 0..<150 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if model.linkJob == nil { break }
                if case .failed = model.linkJob?.phase { break }
            }
            // Give the analysis queue some time so we can verify the result.
            for _ in 0..<60 {
                if model.jobs.isEmpty && model.songs.first?.analysis != nil { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            let result: String
            if let job = model.linkJob, case .failed(let msg) = job.phase {
                result = "FAILED: \(msg)"
            } else {
                let s = model.selectedSong
                result = "OK: songs=\(model.songs.count) title=\(s?.title ?? "-") artist=\(s?.artist ?? "-") duration=\(s?.duration ?? 0) artwork=\(s?.artworkFileName ?? "nil") analyzed=\(s?.analysis != nil) bpm=\(s?.analysis?.bpm ?? 0)"
            }
            if let out = ProcessInfo.processInfo.environment["SONGCARVE_TEST_OUT"] {
                try? result.write(to: URL(fileURLWithPath: out), atomically: true, encoding: .utf8)
            }
            NSApp.terminate(nil)
        }
    }

    /// Development helper: verifies output-device hot-swap keeps playback state and position.
    static func runAudioSwitchTestIfRequested(model: AppModel) {
        guard ProcessInfo.processInfo.environment["SONGCARVE_TEST_AUDIO_SWITCH"] != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let player = model.player
            let devices = player.outputDevices
            let beforeDevice = player.outputDeviceName
            if let song = model.selectedSong {
                model.selectSong(song.id)
            }
            model.togglePlay()
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let wasPlaying = player.isPlaying
            let beforeTime = player.playheadTime()
            let target = devices.first(where: { $0.id != player.outputDeviceID })
            let ok: Bool
            if let target {
                ok = player.selectOutputDevice(target)
            } else {
                ok = false
            }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let afterTime = player.playheadTime()
            let afterPlaying = player.isPlaying
            let afterDevice = player.outputDeviceName
            let line = "wasPlaying=\(wasPlaying) beforeTime=\(String(format: "%.3f", beforeTime)) switched=\(ok) afterPlaying=\(afterPlaying) afterTime=\(String(format: "%.3f", afterTime)) beforeDevice=\(beforeDevice) afterDevice=\(afterDevice) latencyMs=\(String(format: "%.1f", player.outputLatencySeconds * 1000)) devices=\(devices.count)"
            if let out = ProcessInfo.processInfo.environment["SONGCARVE_TEST_OUT"] {
                try? line.write(to: URL(fileURLWithPath: out), atomically: true, encoding: .utf8)
            } else {
                FileHandle.standardError.write((line + "\n").data(using: .utf8) ?? Data())
            }
            if player.isPlaying { model.togglePlay() }
            NSApp.terminate(nil)
        }
    }

    // MARK: - Real window snapshots (captures the live NSWindow contents from inside the app)

    static func runWindowSnapshotsIfRequested(model: AppModel) {
        guard let dirPath = ProcessInfo.processInfo.environment["SONGCARVE_WINDOW_SNAPSHOT_DIR"], !dirPath.isEmpty else { return }
        let dir = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if let rawLang = ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_LANG"], let lang = AppLanguage(rawValue: rawLang) {
                LanguageStore.shared.language = lang
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 500 && $0.contentView != nil }) else {
                try? "no window\n".write(to: dir.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
                return
            }
            window.makeKeyAndOrderFront(nil)
            let songs = model.songs.sorted { $0.dateAdded > $1.dateAdded }
            var variants: [(name: String, mode: ViewMode, song: Song?, instrument: Instrument)] = []
            if let first = songs.first {
                variants.append(("w01_grid_\(slug(first.title))", .grid, first, .guitar))
                variants.append(("w02_diagrams_guitar_\(slug(first.title))", .diagrams, first, .guitar))
            }
            if songs.count > 1 {
                variants.append(("w03_grid_\(slug(songs[1].title))", .grid, songs[1], .guitar))
                variants.append(("w04_diagrams_piano_\(slug(songs[1].title))", .diagrams, songs[1], .piano))
            }
            if songs.count > 2 {
                variants.append(("w05_diagrams_uke_\(slug(songs[2].title))", .diagrams, songs[2], .ukulele))
            }
            if songs.count > 3 {
                variants.append(("w06_diagrams_mandolin_\(slug(songs[3].title))", .diagrams, songs[3], .mandolin))
            }
            for v in variants {
                if let song = v.song { model.selectSong(song.id) }
                model.viewMode = v.mode
                model.instrument = v.instrument
                try? await Task.sleep(nanoseconds: 800_000_000)
                capture(window: window, name: v.name, dir: dir)
            }
            // Playback state on the first song (grid, a few seconds in).
            if let first = songs.first {
                model.selectSong(first.id)
                model.viewMode = .grid
                try? await Task.sleep(nanoseconds: 700_000_000)
                if let a = first.analysis, a.beats.count > 40 {
                    model.seek(to: a.beats[36] + 0.05)
                    model.setRate(1.5)
                }
                model.toggleLoop(bar: 10)
                try? await Task.sleep(nanoseconds: 700_000_000)
                capture(window: window, name: "w07_grid_playing_loop", dir: dir)
                model.clearLoop()
                model.setRate(1.0)
                model.toggleLoop(bar: 10)
                model.togglePlay()
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                capture(window: window, name: "w08_grid_playing", dir: dir)
                if model.player.isPlaying { model.togglePlay() }
                try? await Task.sleep(nanoseconds: 300_000_000)
                model.clearLoop()
                // Diagrams while playing the same song (bass still filtered).
                model.viewMode = .diagrams
                model.instrument = .guitar
                try? await Task.sleep(nanoseconds: 300_000_000)
                model.seek(to: a_beats(first, 20))
                model.togglePlay()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                capture(window: window, name: "w09_diagrams_playing", dir: dir)
                if model.player.isPlaying { model.togglePlay() }
            }

            if ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_STEMS"] != nil {
                await captureStemsFeature(model: model, mainWindow: window, dir: dir)
            }
            if ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_SETTINGS"] != nil {
                await captureSettingsWindow(model: model, dir: dir)
            }
            if ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_SHEETS"] != nil {
                await captureFeatureSheets(model: model, mainWindow: window, dir: dir)
            }
            if ProcessInfo.processInfo.environment["SONGCARVE_SNAPSHOT_EXIT"] != nil {
                exit(0)
            }
        }
    }

    /// Captures the online search sheet (start → results → added), the Suno sheet and the bass menu state.
    private static func captureStemsFeature(model: AppModel, mainWindow: NSWindow, dir: URL) async {
        guard let song = model.songs.sorted(by: { $0.dateAdded > $1.dateAdded }).first else { return }
        model.selectSong(song.id)
        model.viewMode = .grid
        try? await Task.sleep(nanoseconds: 700_000_000)
        if song.stems == nil {
            model.startStemSeparation(song.id)
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            capture(window: mainWindow, name: "w20_stems_separating", dir: dir)
            for _ in 0..<900 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if model.stemJobs[song.id] == nil { break }
            }
        }
        guard let updated = model.songs.first(where: { $0.id == song.id }), updated.stems != nil else {
            try? "stems failed\n".write(to: dir.appendingPathComponent("stems.log"), atomically: true, encoding: .utf8)
            return
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        capture(window: mainWindow, name: "w21_stems_ready", dir: dir)
        model.player.toggleStemMute(.bass)
        try? await Task.sleep(nanoseconds: 800_000_000)
        capture(window: mainWindow, name: "w22_stems_bass_muted", dir: dir)
        model.player.toggleStemSolo(.vocals)
        model.player.toggleStemSolo(.drums)
        try? await Task.sleep(nanoseconds: 800_000_000)
        capture(window: mainWindow, name: "w23_stems_solo_vocals_drums", dir: dir)
        model.player.resetStemMix()
        if let a = updated.analysis, a.beats.count > 40 {
            model.seek(to: a.beats[36] + 0.05)
            model.toggleLoop(bar: 10)
        }
        model.togglePlay()
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        capture(window: mainWindow, name: "w24_stems_playing", dir: dir)
        if model.player.isPlaying { model.togglePlay() }
        model.clearLoop()
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    private static func captureSettingsWindow(model: AppModel, dir: URL) async {
        let tabs: [(SettingsTab, String)] = [(.general, "w30_settings_general"), (.library, "w31_settings_library"), (.license, "w32_settings_license"), (.about, "w33_settings_about")]
        let window = NSWindow(contentRect: NSRect(x: 300, y: 200, width: 700, height: 590), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Songcarve Settings"
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        for (tab, name) in tabs {
            let view = SettingsView(initialTab: tab).environmentObject(model).frame(width: 700, height: 590)
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 700, height: 590)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            capture(window: window, name: name, dir: dir)
        }
        window.orderOut(nil)
    }

    private static func captureFeatureSheets(model: AppModel, mainWindow: NSWindow, dir: URL) async {
        // --- Online search sheet
        model.viewMode = .grid
        model.openSearchSheet()
        try? await Task.sleep(nanoseconds: 900_000_000)
        if let sheet = sheetWindow(excluding: mainWindow) { capture(window: sheet, name: "w10_search_start", dir: dir) }
        else { try? "search sheet #1 not found (windows: \(NSApp.windows.map { "\($0.title):\($0.frame.width)x\($0.frame.height):sheet=\($0.isSheet):parent=\($0.sheetParent != nil)" }))\n".write(to: dir.appendingPathComponent("sheets.log"), atomically: true, encoding: .utf8) }

        model.search.search(query: "knockin on heavens door bob dylan")
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !model.search.isSearching { break }
        }
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        if let sheet = sheetWindow(excluding: mainWindow) { capture(window: sheet, name: "w11_search_results", dir: dir) }

        if let first = model.search.results.first {
            model.importSearchResult(first)
            for _ in 0..<150 {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if case .added = model.search.imports[first.id]?.phase { break }
                if case .failed = model.search.imports[first.id]?.phase { break }
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
            if let sheet = sheetWindow(excluding: mainWindow) { capture(window: sheet, name: "w12_search_added", dir: dir) }
        }
        model.showSearchSheet = false
        try? await Task.sleep(nanoseconds: 800_000_000)

        // --- Suno sheet
        model.openSunoSheet()
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        if let sheet = sheetWindow(excluding: mainWindow) { capture(window: sheet, name: "w13_suno_connect", dir: dir) }
        await model.suno.connect(withRaw: "invalid-token")
        try? await Task.sleep(nanoseconds: 600_000_000)
        if let sheet = sheetWindow(excluding: mainWindow) { capture(window: sheet, name: "w14_suno_error", dir: dir) }

        // Embedded Suno login web view.
        model.suno.loginPresented = true
        try? await Task.sleep(nanoseconds: 10_000_000_000)
        if let loginSheet = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width >= 900 && $0.frame.width <= 1150 && $0.frame.height >= 600 }) {
            capture(window: loginSheet, name: "w15_suno_login", dir: dir)
        } else {
            try? "login sheet not found (windows: \(NSApp.windows.map { "\($0.title):\(Int($0.frame.width))x\(Int($0.frame.height)):sheet=\($0.isSheet):parent=\($0.sheetParent != nil)" }))\n".write(to: dir.appendingPathComponent("login.log"), atomically: true, encoding: .utf8)
        }
        model.suno.loginPresented = false
        try? await Task.sleep(nanoseconds: 500_000_000)
        model.showSunoSheet = false
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    private static func sheetWindow(excluding main: NSWindow) -> NSWindow? {
        if let sheet = NSApp.windows.first(where: { $0 !== main && $0.isVisible && ($0.sheetParent != nil || $0.isSheet) && $0.frame.width > 300 }) {
            return sheet
        }
        return NSApp.windows.first { $0 !== main && $0.isVisible && $0.contentView != nil && $0.frame.width >= 600 && $0.frame.width <= 1300 && $0.frame.height >= 400 }
    }

    private static func a_beats(_ song: Song, _ index: Int) -> Double {
        guard let a = song.analysis, !a.beats.isEmpty else { return 0 }
        return a.beats[min(index, a.beats.count - 1)] + 0.05
    }

    private static func capture(window: NSWindow, name: String, dir: URL) {
        guard let contentView = window.contentView else { return }
        let bounds = contentView.bounds
        // 1) AppKit cacheDisplay → the classic in-app view snapshot (includes AppKit controls).
        if let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) {
            contentView.cacheDisplay(in: bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent(name + ".png"))
            }
        }
        // 2) Core Animation layer.render → tile contents (often captures SwiftUI better).
        let scale = window.backingScaleFactor
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)
        if let layer = contentView.layer,
           let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.scaleBy(x: scale, y: scale)
            layer.render(in: ctx)
            if let image = ctx.makeImage() {
                let rep = NSBitmapImageRep(cgImage: image)
                if let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent(name + "_layer.png"))
                }
            }
        }
    }

    private static func slug(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let parts = s.lowercased().components(separatedBy: allowed.inverted).filter { !$0.isEmpty }
        return parts.prefix(3).joined(separator: "_")
    }

    private static func renderImage(_ view: AnyView, scale: CGFloat) -> NSImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.proposedSize = .unspecified
        return renderer.nsImage
    }

    private static func save(_ image: NSImage, name: String, dir: URL) {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent(name + ".png"))
    }

    private static func renderToPNG(model: AppModel, name: String, dir: URL, size: CGSize) {
        let view = RootView()
            .environmentObject(model)
            .frame(width: size.width, height: size.height)
            .preferredColorScheme(.dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        renderer.proposedSize = ProposedViewSize(size)
        if let nsImage = renderer.nsImage {
            save(nsImage, name: name, dir: dir)
        }
    }
}
