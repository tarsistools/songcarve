import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SongcarveCore

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var dropTargeted = false

    private static let importTypes: [UTType] = {
        var types: [UTType] = [.audio, .movie]
        for ext in ["mp3", "m4a", "flac", "wav", "aiff", "aac", "mp4"] {
            if let t = UTType(filenameExtension: ext), !types.contains(t) { types.append(t) }
        }
        return types
    }()

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 300)
            ZStack {
                background
                if let song = model.selectedSong {
                    SongDetailView(song: song)
                        .id(song.id)
                } else {
                    EmptyStateView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg)
        .environmentObject(model.player)
        .background(alignment: .top) {
            WindowDragArea()
                .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
        }
        .overlay {
            if dropTargeted {
                DropOverlay()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: dropTargeted)
        .onDrop(of: [UTType.fileURL.identifier, UTType.url.identifier], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
            return true
        }
        .fileImporter(isPresented: $model.showFileImporter, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                model.addLocalFiles(urls)
            case .failure(let error):
                model.errorMessage = TF("No se pudieron abrir los archivos: %@", error.localizedDescription)
            }
        }
        .alert("Algo no ha ido bien", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button(T("Entendido"), role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(message: toast)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .sheet(isPresented: $model.showLinkSheet) {
            AddByLinkView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showSearchSheet) {
            SearchSongsView()
                .environmentObject(model)
                .environmentObject(model.search)
        }
        .sheet(isPresented: $model.showSunoSheet) {
            SunoView()
                .environmentObject(model)
                .environmentObject(model.suno)
        }
        .sheet(isPresented: $model.showPaywall) {
            PaywallView()
                .environmentObject(model)
        }
        .onAppear {
            KeyboardMonitor.shared.start(model: model)
            SnapshotSupport.runIfRequested(model: model)
            SnapshotSupport.runWindowSnapshotsIfRequested(model: model)
            SnapshotSupport.runLinkImportTestIfRequested(model: model)
            SnapshotSupport.runAudioSwitchTestIfRequested(model: model)
        }
        .preferredColorScheme(.dark)
    }

    private var background: some View {
        ZStack {
            Theme.bg
            GeometryReader { geo in
                ZStack {
                    RadialGradient(colors: [Color(hex: 0xC9A15A).opacity(0.14), Color.clear],
                                   center: .topTrailing, startRadius: 10, endRadius: 600)
                    RadialGradient(colors: [Color(hex: 0x8E2B3A).opacity(0.16), Color.clear],
                                   center: .bottomLeading, startRadius: 10, endRadius: 560)
                    ArtDecoBackdrop()
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Drag & drop

    private func handleDrop(_ providers: [NSItemProvider]) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                        lock.lock(); urls.append(url); lock.unlock()
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.url.identifier) { data, _ in
                    if let data, let string = String(data: data, encoding: .utf8) {
                        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                            lock.lock(); urls.append(url); lock.unlock()
                        }
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            model.handleIncomingURLs(urls)
        }
    }
}

// MARK: - Drop overlay

struct DropOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.accentSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.violet, style: StrokeStyle(lineWidth: 2, dash: [9, 7]))
                )
                .padding(26)
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text(T("Suelta aquí tus canciones o enlaces"))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(T("MP3, M4A, WAV, FLAC, AIFF, MP4 o una URL de YouTube / SoundCloud"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textDim)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Toast

struct ToastView: View {
    let message: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.green)
            Text(message)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            Capsule().fill(Theme.panelHi)
        )
        .overlay(Capsule().stroke(Theme.borderHi, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 8)
    }
}

// MARK: - Keyboard shortcuts

/// Global key monitor so Space / arrows work without stealing keys from text fields.
@MainActor
final class KeyboardMonitor {
    static let shared = KeyboardMonitor()
    private var monitor: Any?
    private weak var model: AppModel?

    func start(model: AppModel) {
        self.model = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated {
                guard let model = self.model else { return event }
                return self.handle(event, model: model)
            }
        }
    }

    private func handle(_ event: NSEvent, model: AppModel) -> NSEvent? {
        // Ignore when a text field is being edited or a modal/sheet is open.
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView { return event }
        if model.showLinkSheet || model.showFileImporter || NSApp.keyWindow?.attachedSheet != nil { return event }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard mods.isEmpty else { return event }
        guard model.selectedSong != nil, model.selectedSong?.analysis != nil else { return event }
        switch event.keyCode {
        case 49: // Space
            model.togglePlay()
            return nil
        case 123: // Left arrow
            model.stepBar(-1)
            return nil
        case 124: // Right arrow
            model.stepBar(1)
            return nil
        case 126: // Up arrow
            model.transpose(by: 1)
            return nil
        case 125: // Down arrow
            model.transpose(by: -1)
            return nil
        default:
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                if chars == "l" {
                    model.toggleLoop()
                    return nil
                }
            }
            return event
        }
    }
}
