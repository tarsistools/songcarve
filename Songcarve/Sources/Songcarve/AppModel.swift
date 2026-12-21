import Foundation
import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import Combine
import QuartzCore
import SongcarveCore

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, favorites
    var id: String { rawValue }
}

struct AnalysisJob: Equatable {
    var fraction: Double
    var stage: String
}

struct LinkImportJob: Equatable {
    enum Phase: Equatable { case working, failed(String) }
    var stage: String
    var progress: Double
    var phase: Phase = .working
}

/// Progress of an AI stem separation job for a song.
struct StemJob: Equatable {
    var fraction: Double
    var stage: String
    var queued: Bool = false
}

/// Load state of the remote lyrics lookup for a song (nil means idle or already loaded).
enum LyricsLoadStatus: Equatable {
    case loading
    case notFound
    case failed(String)
}

/// Import progress for a row in the online search results or the Suno song list.
struct ImportState: Equatable {
    enum Phase: Equatable { case working, failed(String), added }
    var stage: String
    var progress: Double
    var phase: Phase = .working
    var songID: UUID? = nil
}

enum ViewMode: String, CaseIterable, Identifiable {
    case grid, diagrams
    var id: String { rawValue }
    var title: String { self == .grid ? "Acordes" : "Diagramas" }
    var icon: String { self == .grid ? "square.grid.3x2.fill" : "guitars.fill" }
}

@MainActor
final class AppModel: ObservableObject {

    // MARK: Published state

    @Published var songs: [Song] = []
    @Published var selectedSongID: UUID?
    @Published var filter: LibraryFilter = .all
    @Published var searchText: String = ""
    @Published var collections: [SongCollection] = []
    @Published var selectedCollectionID: UUID?
    @Published var globalSyncOffsetMs: Double = 0
    @Published var jobs: [UUID: AnalysisJob] = [:]
    @Published var stemJobs: [UUID: StemJob] = [:]
    @Published var lyricsStatus: [UUID: LyricsLoadStatus] = [:]
    @Published var licenseStatus: LicenseStatus = LicenseManager.initialStatus()
    @Published var previewSecondsUsed: Double = 0
    @Published var showPaywall = false
    @Published var licenseNotice: String?
    @Published var licenseIsValidating = false
    @Published var isOfflineGraceActive = false
    @Published var settingsTabRequest: SettingsTab?
    @Published var settingsTabRequestID = 0
    @Published var errorMessage: String?
    @Published var toast: String?

    @Published var showLinkSheet = false
    @Published var showSearchSheet = false
    @Published var showSunoSheet = false
    @Published var linkPrefill = ""
    @Published var linkJob: LinkImportJob?

    @Published var viewMode: ViewMode = .grid { didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "songcarve.viewMode") } }
    @Published var instrument: Instrument = .guitar { didSet { UserDefaults.standard.set(instrument.rawValue, forKey: "songcarve.instrument") } }
    @Published var countInEnabled: Bool = false { didSet { UserDefaults.standard.set(countInEnabled, forKey: "songcarve.countIn") } }
    @Published var editMode: Bool = false
    @Published var loopRange: ClosedRange<Double>?
    @Published var showFileImporter = false
    @Published var isDropTargeted = false
    @Published var isPreparingImport = false

    let player = PlayerEngine()
    let store: LibraryStore
    let search = SongSearchModel()
    let suno = SunoAccountModel()
    let chordify = ChordifyImportModel()
    private(set) var ytDlpAvailable: Bool

    private var queue: [UUID] = []
    private var processing = false
    private var stemQueue: [UUID] = []
    private var stemProcessing = false
    private var stemTasks: [UUID: Task<Void, Never>] = [:]
    private var toastTask: Task<Void, Never>?
    private var previewTimer: Timer?
    private var lastPreviewTick: Double = CACurrentMediaTime()
    private var licenseValidatorTimer: Timer?
    private var lastLicenseCheck: Date?
    private var licenseActivityObserver: NSObjectProtocol?

    // MARK: Init

    init(store: LibraryStore? = nil, startQueue: Bool = true) {
        let resolvedStore: LibraryStore
        if let store {
            resolvedStore = store
        } else {
            resolvedStore = LibraryStore(baseURL: LibraryStore.resolveBaseURL())
        }
        self.store = resolvedStore
        self.ytDlpAvailable = LinkImporter.isYtDlpAvailable
        resolvedStore.ensureDirectories()
        let loaded = resolvedStore.loadSongs()
        self.songs = loaded
        _ = resolvedStore.cleanupOrphans(referencedSongs: loaded)
        let storedCollections = resolvedStore.loadCollections()
        let validSongIDs = Set(loaded.map { $0.id })
        self.collections = storedCollections.map { collection in
            var copy = collection
            copy.songIDs = copy.songIDs.filter { validSongIDs.contains($0) }
            return copy
        }
        if self.collections != storedCollections {
            try? resolvedStore.saveCollections(self.collections)
        }

        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "songcarve.viewMode"), let mode = ViewMode(rawValue: raw) { self.viewMode = mode }
        if let raw = defaults.string(forKey: "songcarve.instrument"), let inst = Instrument(rawValue: raw) { self.instrument = inst }
        self.countInEnabled = defaults.bool(forKey: "songcarve.countIn")
        self.globalSyncOffsetMs = defaults.double(forKey: "songcarve.syncOffsetMs")
        self.previewSecondsUsed = min(Double(AppConfig.previewSeconds), max(0, defaults.double(forKey: AppConfig.previewSecondsUsedKey)))

        player.onError = { [weak self] message in
            self?.errorMessage = message
        }
        player.canStartPlayback = { [weak self] in
            guard let self else { return true }
            return self.isLicensed || self.previewRemainingSeconds > 0.001
        }
        player.onPlaybackBlocked = { [weak self] in
            self?.showPaywall = true
        }
        player.onOutputDeviceChanged = { [weak self] message in
            self?.showToast(message)
        }

        if let first = songs.sorted(by: { $0.dateAdded > $1.dateAdded }).first {
            selectSong(first.id)
        }
        if startQueue {
            for song in songs where song.analysis == nil {
                enqueueAnalysis(song.id)
            }
        }
        startPreviewMonitor()
        startLicenseMaintenance()
    }

    // MARK: Derived

    var selectedSong: Song? {
        guard let id = selectedSongID else { return nil }
        return songs.first { $0.id == id }
    }

    var selectedCollection: SongCollection? {
        guard let id = selectedCollectionID else { return nil }
        return collections.first { $0.id == id }
    }

    var filteredSongs: [Song] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let base: [Song]
        if let collection = selectedCollection {
            let ids = Set(collection.songIDs)
            base = songs.filter { ids.contains($0.id) }
        } else if filter == .favorites {
            base = songs.filter { $0.isFavorite }
        } else {
            base = songs
        }
        return base.filter { song in
            if q.isEmpty { return true }
            let hay = (song.title + " " + song.artist)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return hay.contains(q)
        }.sorted { $0.dateAdded > $1.dateAdded }
    }

    var favoriteCount: Int { songs.filter { $0.isFavorite }.count }

    var loopedBar: Int? {
        guard let song = selectedSong, let range = loopRange else { return nil }
        let beat = song.beatIndex(at: range.lowerBound + 0.02)
        return beat / max(1, song.beatsPerBar)
    }

    func job(for id: UUID) -> AnalysisJob? { jobs[id] }

    // MARK: Library actions

    func selectSong(_ id: UUID?) {
        if id == selectedSongID {
            return
        }
        selectedSongID = id
        editMode = false
        loopRange = nil
        guard let id, let song = songs.first(where: { $0.id == id }) else {
            player.unload()
            return
        }
        player.setRate(1.0)
        player.setLoop(nil)
        if let stemURLs = store.stemURLs(for: song) {
            _ = player.loadStems(stemURLs, duration: song.duration)
        } else {
            _ = player.load(url: store.audioURL(for: song), duration: song.duration)
        }
        if song.analysis == nil && jobs[id] == nil {
            enqueueAnalysis(id)
        }
        if song.lyrics == nil && lyricsStatus[id] == nil {
            fetchLyrics(for: id)
        }
        applySyncOffset(for: song)
    }

    func toggleFavorite(_ id: UUID) {
        guard let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        songs[idx].isFavorite.toggle()
        save()
    }

    func removeSong(_ id: UUID) {
        guard let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        let song = songs[idx]
        queue.removeAll { $0 == id }
        jobs[id] = nil
        lyricsStatus[id] = nil
        songs.remove(at: idx)
        removeSongFromAllCollections(id)
        store.deleteFiles(for: song)
        if selectedSongID == id {
            jobs[id] = nil
            lyricsStatus[id] = nil
            loopRange = nil
            selectedSongID = nil
            player.unload()
            if !songs.isEmpty {
                let next = songs[min(idx, songs.count - 1)]
                selectSong(next.id)
            }
        }
        save()
        showToast(TF("«%@» eliminada", song.title))
    }

    func revealInFinder(_ song: Song) {
        let url = store.audioURL(for: song)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Collections (folders & playlists)

    private func saveCollections() {
        do {
            try store.saveCollections(collections)
        } catch {
            errorMessage = TF("No se pudieron guardar las carpetas y listas: %@", error.localizedDescription)
        }
    }

    func selectCollection(_ id: UUID?) {
        selectedCollectionID = id
        if id != nil { filter = .all }
    }

    @discardableResult
    func createCollection(name: String, kind: CollectionKind) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let collection = SongCollection(name: trimmed, kind: kind)
        collections.append(collection)
        saveCollections()
        return collection.id
    }

    func renameCollection(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[idx].name = trimmed
        saveCollections()
    }

    func deleteCollection(_ id: UUID) {
        collections.removeAll { $0.id == id }
        if selectedCollectionID == id { selectedCollectionID = nil }
        saveCollections()
    }

    func toggleSong(_ songID: UUID, in collectionID: UUID) {
        guard let idx = collections.firstIndex(where: { $0.id == collectionID }) else { return }
        if let songIdx = collections[idx].songIDs.firstIndex(of: songID) {
            collections[idx].songIDs.remove(at: songIdx)
        } else {
            collections[idx].songIDs.append(songID)
        }
        saveCollections()
    }

    func addSong(_ songID: UUID, to collectionID: UUID) {
        guard let idx = collections.firstIndex(where: { $0.id == collectionID }),
              !collections[idx].songIDs.contains(songID) else { return }
        collections[idx].songIDs.append(songID)
        saveCollections()
    }

    func removeSong(_ songID: UUID, from collectionID: UUID) {
        guard let idx = collections.firstIndex(where: { $0.id == collectionID }) else { return }
        collections[idx].songIDs.removeAll { $0 == songID }
        saveCollections()
    }

    private func removeSongFromAllCollections(_ songID: UUID) {
        var changed = false
        for idx in collections.indices where collections[idx].songIDs.contains(songID) {
            collections[idx].songIDs.removeAll { $0 == songID }
            changed = true
        }
        if changed { saveCollections() }
    }

    // MARK: Visual sync compensation

    func effectiveSyncOffsetMs(for song: Song) -> Double {
        song.syncOffsetMs ?? globalSyncOffsetMs
    }

    private func applySyncOffset(for song: Song?) {
        guard let song else {
            player.manualOffsetSeconds = 0
            return
        }
        player.manualOffsetSeconds = effectiveSyncOffsetMs(for: song) / 1000.0
    }

    /// Sets the per-song visual offset in milliseconds (positive = cursor ahead of audio).
    func setSyncOffsetMs(_ ms: Double) {
        guard let id = selectedSongID, let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        let clamped = max(-500, min(500, ms.rounded()))
        songs[idx].syncOffsetMs = clamped
        save()
        applySyncOffset(for: songs[idx])
    }

    /// Resets this song's offset to 0 ms (overrides the global default for this song).
    func resetSyncOffsetMs() {
        guard let id = selectedSongID, let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        songs[idx].syncOffsetMs = 0
        save()
        applySyncOffset(for: songs[idx])
    }

    /// Global default offset for songs without a per-song override.
    func setGlobalSyncOffsetMs(_ ms: Double) {
        let clamped = max(-500, min(500, ms.rounded()))
        globalSyncOffsetMs = clamped
        UserDefaults.standard.set(clamped, forKey: "songcarve.syncOffsetMs")
        if let song = selectedSong, song.syncOffsetMs == nil {
            applySyncOffset(for: song)
        }
    }

    // MARK: Audio output selection

    func selectOutputDevice(_ device: AudioOutputDevice) {
        if player.selectOutputDevice(device) {
            showToast(TF("Salida de audio: %@", device.name))
        } else {
            errorMessage = T("No se pudo cambiar el dispositivo de salida de audio.")
        }
    }

    func useSystemDefaultOutputDevice() {
        if player.useSystemDefaultOutputDevice() {
            showToast(T("Salida de audio predeterminada del sistema"))
        } else {
            errorMessage = T("No se pudo usar la salida de audio predeterminada del sistema.")
        }
    }

    // MARK: Chordify / manual link fallback

    func openLinkSheetFromSearch(prefill: String = "") {
        showLinkSheet = false
        showSearchSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.openLinkSheet(prefill: prefill)
        }
    }

    /// Imports one Chordify profile entry through the existing link pipeline, preserving Chordify metadata.
    func importChordifySong(_ entry: ChordifyProfileSong, session: ChordifySession, client: any ChordifyImporting,
                            onProgress: @escaping @MainActor (String, Double) -> Void) async throws -> Song {
        onProgress(T("Resolviendo enlace de Chordify…"), 0.02)
        let target = try await client.importTarget(for: entry, session: session)
        let imported = try await prepareLinkSong(url: target) { stage, progress in
            onProgress(stage ?? T("Importando canción…"), 0.05 + 0.78 * (progress ?? 0))
        }
        var finalSong = imported
        let cleanTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = entry.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty { finalSong.title = cleanTitle }
        if !cleanArtist.isEmpty { finalSong.artist = cleanArtist }
        onProgress(T("Añadiendo a la biblioteca…"), 0.94)
        insertPreparedSong(finalSong)
        return finalSong
    }

    private func save() {
        do {
            try store.saveSongs(songs)
        } catch {
            errorMessage = TF("No se pudo guardar la biblioteca: %@", error.localizedDescription)
        }
    }

    private func insertPreparedSong(_ song: Song) {
        songs.insert(song, at: 0)
        save()
        enqueueAnalysis(song.id)
        if selectedSongID == nil {
            selectSong(song.id)
        }
    }

    // MARK: Import — local files

    func addLocalFiles(_ urls: [URL]) {
        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return }
        isPreparingImport = true
        Task {
            var added = 0
            for url in files {
                do {
                    let song = try await Self.prepareLocalSong(url: url, store: store)
                    self.insertPreparedSong(song)
                    added += 1
                } catch {
                    self.errorMessage = TF("%@: %@", url.lastPathComponent, error.localizedDescription)
                }
            }
            self.isPreparingImport = false
            if added > 0 {
                self.showToast(added == 1 ? T("Canción añadida · analizando…") : TF("%d canciones añadidas · analizando…", added))
            }
        }
    }

    nonisolated static func prepareLocalSong(url: URL, store: LibraryStore) async throws -> Song {
        let fm = FileManager.default
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard fm.fileExists(atPath: url.path) else {
            throw SongcarveError.decodeFailed(T("El archivo ya no está disponible."))
        }
        let ext = url.pathExtension.lowercased()
        let known = LibraryStore.isSupportedAudioExtension(ext)
        let playbackOK = AudioDecoder.canOpenForPlayback(url: url)
        if !known && !playbackOK {
            throw SongcarveError.unsupportedFormat(TF("Formato .%@ no compatible. Formatos admitidos: MP3, M4A, AAC, WAV, AIFF, FLAC, MP4.", ext.isEmpty ? "?" : ext))
        }

        let id = UUID()
        let meta = MetadataReader.read(url: url)
        let guess = MetadataReader.guessFromFilename(url.lastPathComponent)
        var title = (meta.title?.isEmpty == false ? meta.title! : guess.title)
        var artist = (meta.artist?.isEmpty == false ? meta.artist! : guess.artist)
        if title.trimmingCharacters(in: .whitespaces).isEmpty { title = url.deletingPathExtension().lastPathComponent }
        if artist.trimmingCharacters(in: .whitespaces).isEmpty { artist = "" }

        var sourceForLibrary = url
        var tempConverted: URL?
        defer { if let tempConverted { try? fm.removeItem(at: tempConverted) } }
        if !playbackOK {
            let converted = try await convertToM4A(source: url)
            sourceForLibrary = converted
            tempConverted = converted
        }

        let fileName = try store.importAudio(from: sourceForLibrary, id: id)
        var artworkName: String?
        if let data = meta.artworkData {
            artworkName = store.saveArtwork(data: data, songID: id)
        }
        let duration = meta.duration ?? 0
        return Song(id: id, title: title, artist: artist, duration: duration, fileName: fileName,
                    artworkFileName: artworkName, sourceURL: nil, originalFilename: url.lastPathComponent,
                    dateAdded: Date(), isFavorite: false, transpose: 0, capo: 0, simplify: false,
                    overrides: [:], analysis: nil)
    }

    /// Converts an audio file that AVAudioFile cannot open into Apple M4A (AAC) via AVAssetExportSession.
    nonisolated static func convertToM4A(source: URL) async throws -> URL {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw SongcarveError.unsupportedFormat(TF("El formato de «%@» no es compatible con el reproductor de macOS.", source.lastPathComponent))
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("songcarve-\(UUID().uuidString).m4a")
        try? FileManager.default.removeItem(at: out)
        session.outputURL = out
        session.outputFileType = .m4a
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                continuation.resume()
            }
        }
        guard session.status == .completed, FileManager.default.fileExists(atPath: out.path) else {
            throw SongcarveError.unsupportedFormat(TF("No se pudo convertir «%@» a un formato reproducible.", source.lastPathComponent))
        }
        return out
    }

    // MARK: Import — links

    func openLinkSheet(prefill: String = "") {
        showSearchSheet = false
        showSunoSheet = false
        if prefill.isEmpty {
            linkPrefill = ""
            if case .failed = linkJob?.phase { linkJob = nil }
        } else {
            linkPrefill = prefill
        }
        showLinkSheet = true
    }

    func openSearchSheet(prefill: String = "") {
        showLinkSheet = false
        showSunoSheet = false
        if !prefill.isEmpty { search.query = prefill }
        showSearchSheet = true
    }

    func openSunoSheet() {
        showLinkSheet = false
        showSearchSheet = false
        showSunoSheet = true
    }

    /// "¿Tienes enlace?" link inside the search sheet.
    func switchFromSearchToLink() {
        let q = search.query.trimmingCharacters(in: .whitespacesAndNewlines)
        showSearchSheet = false
        let prefill = LinkImporter.looksLikeURL(q) ? q : ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.openLinkSheet(prefill: prefill)
        }
    }

    /// "Buscar por nombre" link inside the add-by-link sheet.
    func switchFromLinkToSearch() {
        let q = linkPrefill.trimmingCharacters(in: .whitespacesAndNewlines)
        showLinkSheet = false
        let query = (!q.isEmpty && !LinkImporter.looksLikeURL(q)) ? q : ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.openSearchSheet()
            if !query.isEmpty {
                self.search.query = query
                self.search.search()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.search.focusRequest += 1 }
            }
        }
    }

    func revealLibraryInFinder() {
        store.ensureDirectories()
        NSWorkspace.shared.activateFileViewerSelecting([store.baseURL])
    }

    func handleIncomingURLs(_ urls: [URL]) {
        let files = urls.filter { $0.isFileURL }
        let remotes = urls.filter { !$0.isFileURL && ($0.scheme == "http" || $0.scheme == "https") }
        if !files.isEmpty { addLocalFiles(files) }
        if let first = remotes.first {
            showSearchSheet = false
            showSunoSheet = false
            linkPrefill = first.absoluteString
            showLinkSheet = true
            startLinkImport(first.absoluteString)
        }
    }

    func startLinkImport(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LinkImporter.looksLikeURL(raw), let url = URL(string: raw) else {
            linkJob = LinkImportJob(stage: T("Enlace no válido"), progress: 0,
                                    phase: .failed("Escribe una URL completa que empiece por http:// o https://"))
            return
        }
        if case .working = linkJob?.phase { return }
        linkPrefill = raw
        ytDlpAvailable = LinkImporter.isYtDlpAvailable
        linkJob = LinkImportJob(stage: T(LinkImporter.isDirectAudioURL(url) ? "Preparando descarga…" : "Consultando el enlace…"), progress: 0.02)
        Task {
            do {
                let song = try await self.prepareLinkSong(url: url) { [weak self] stage, progress in
                    self?.updateLink(stage: stage, progress: progress)
                }
                self.insertPreparedSong(song)
                self.linkJob = nil
                self.showLinkSheet = false
                self.linkPrefill = ""
                self.showToast(TF("«%@» añadida · analizando…", song.title))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.linkJob = LinkImportJob(stage: T("No se pudo importar"), progress: 0, phase: .failed(message))
            }
        }
    }

    private func updateLink(stage: String? = nil, progress: Double? = nil) {
        guard var job = linkJob else { return }
        if let stage { job.stage = stage }
        if let progress { job.progress = max(job.progress, min(1.0, progress)) }
        linkJob = job
    }

    /// Shared pipeline for remote songs (links, search results): metadata → download → playable file → library → artwork.
    private func prepareLinkSong(url: URL, onUpdate: @escaping @MainActor (_ stage: String?, _ progress: Double?) -> Void) async throws -> Song {
        let id = UUID()
        let fm = FileManager.default
        let tmpDir = store.importsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        try? fm.removeItem(at: tmpDir)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let meta = try await LinkImporter.fetchMetadata(url: url) { stage in
            Task { @MainActor in onUpdate(stage, nil) }
        }
        let downloaded = try await LinkImporter.downloadAudio(url: url, into: tmpDir, metadata: meta) { p, stage in
            Task { @MainActor in onUpdate(stage, 0.04 + 0.78 * p) }
        }
        onUpdate(T("Preparando el audio…"), 0.86)
        var playable = downloaded
        if !AudioDecoder.canOpenForPlayback(url: downloaded) {
            playable = try await Self.convertToM4A(source: downloaded)
        }
        // If conversion produced a temp file outside tmpDir, clean it up later via adoptFile move.
        let fileName = try store.adoptFile(at: playable, id: id)
        if playable.path.hasPrefix(fm.temporaryDirectory.path) { try? fm.removeItem(at: playable) }

        onUpdate("Guardando portada y metadatos…", 0.92)
        var artworkName: String?
        if let thumb = meta.thumbnailURL, let data = await LinkImporter.fetchImageData(from: thumb) {
            artworkName = store.saveArtwork(data: data, songID: id)
        }
        let localURL = store.songsDirectory.appendingPathComponent(fileName)
        let embedded = MetadataReader.read(url: localURL)
        var title = meta.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = meta.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = embedded.title ?? "Canción" }
        if artist.isEmpty { artist = embedded.artist ?? "" }
        if artworkName == nil, let data = embedded.artworkData {
            artworkName = store.saveArtwork(data: data, songID: id)
        }
        var duration = meta.duration ?? embedded.duration ?? 0
        if duration <= 0 {
            let asset = AVURLAsset(url: localURL)
            let s = CMTimeGetSeconds(asset.duration)
            if s.isFinite && s > 0 { duration = s }
        }
        return Song(id: id, title: title, artist: artist, duration: duration, fileName: fileName,
                    artworkFileName: artworkName, sourceURL: url.absoluteString, originalFilename: nil,
                    dateAdded: Date(), isFavorite: false, transpose: 0, capo: 0, simplify: false,
                    overrides: [:], analysis: nil)
    }

    // MARK: Import — online search results

    func importSearchResult(_ result: SearchResult) {
        if case .working = search.imports[result.id]?.phase { return }
        search.imports[result.id] = ImportState(stage: T(LinkImporter.isDirectAudioURL(result.pageURL) ? "Preparando descarga…" : "Consultando el enlace…"), progress: 0.02, phase: .working, songID: nil)
        ytDlpAvailable = LinkImporter.isYtDlpAvailable
        Task {
            do {
                let song = try await self.prepareLinkSong(url: result.pageURL) { [weak self] stage, progress in
                    self?.updateRowImport(result.id, collection: .search, stage: stage, progress: progress)
                }
                self.insertPreparedSong(song)
                self.search.imports[result.id] = ImportState(stage: T("Añadida · analizando…"), progress: 1.0, phase: .added, songID: song.id)
                self.showToast(TF("«%@» añadida · analizando…", song.title))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.search.imports[result.id] = ImportState(stage: T("Error"), progress: 0, phase: .failed(message), songID: nil)
            }
        }
    }

    private enum ImportCollection { case search, suno }

    private func updateRowImport(_ id: String, collection: ImportCollection, stage: String?, progress: Double?) {
        switch collection {
        case .search:
            guard var state = search.imports[id], case .working = state.phase else { return }
            if let stage { state.stage = stage }
            if let progress { state.progress = max(state.progress, min(1.0, progress)) }
            search.imports[id] = state
        case .suno:
            guard var state = suno.imports[id], case .working = state.phase else { return }
            if let stage { state.stage = stage }
            if let progress { state.progress = max(state.progress, min(1.0, progress)) }
            suno.imports[id] = state
        }
    }

    /// Existing library song with the same title and artist (normalized), for the "already in your library" tag.
    func existingSong(matchingTitle title: String, artist: String) -> Song? {
        func norm(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        }
        let t = norm(title)
        let a = norm(artist)
        guard !t.isEmpty else { return nil }
        return songs.first { song in
            let st = norm(song.title)
            let sa = norm(song.artist)
            if st != t { return false }
            return a.isEmpty || sa.isEmpty || sa == a || sa.contains(a) || a.contains(sa)
        }
    }

    /// Closes the search sheet and opens the song that was just added.
    func openAddedSong(_ songID: UUID?) {
        guard let songID else { return }
        showSearchSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.selectSong(songID)
        }
    }

    /// Closes the Suno sheet and opens the song that was just added.
    func openSunoAddedSong(_ songID: UUID?) {
        guard let songID else { return }
        showSunoSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.selectSong(songID)
        }
    }

    // MARK: Import — Suno account songs

    func importSunoSong(_ sunoSong: SunoSong) {
        let key = sunoSong.id
        if case .working = suno.imports[key]?.phase { return }
        guard let token = suno.clientToken else {
            suno.imports[key] = ImportState(stage: T("Sin conexión"), progress: 0, phase: .failed(SunoConnectionError.notConnected.errorDescription ?? "Conecta tu cuenta de Suno."), songID: nil)
            return
        }
        suno.imports[key] = ImportState(stage: T("Abriendo sesión de Suno…"), progress: 0.03, phase: .working, songID: nil)
        Task {
            do {
                let id = UUID()
                let fm = FileManager.default
                let tmpDir = self.store.importsDirectory.appendingPathComponent("suno-\(id.uuidString)", isDirectory: true)
                try? fm.removeItem(at: tmpDir)
                try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: tmpDir) }

                let onProgress: (Double, String) -> Void = { [weak self] p, stage in
                    Task { @MainActor in self?.updateRowImport(key, collection: .suno, stage: stage, progress: 0.05 + 0.6 * p) }
                }
                let downloaded: URL
                if token.hasPrefix("__session.") {
                    downloaded = try await SunoClient.downloadAudio(song: sunoSong, jwt: String(token.dropFirst("__session.".count)), into: tmpDir, progress: onProgress)
                } else {
                    downloaded = try await SunoClient.downloadAudio(song: sunoSong, clientToken: token, into: tmpDir, progress: onProgress)
                }
                self.updateRowImport(key, collection: .suno, stage: T("Preparando el audio…"), progress: 0.7)
                var playable = downloaded
                if !AudioDecoder.canOpenForPlayback(url: downloaded) {
                    do {
                        playable = try await Self.convertToM4A(source: downloaded)
                    } catch {
                        throw SunoConnectionError.noAudio(T("Suno ha devuelto el audio en un formato protegido o no compatible con macOS. Descarga esta canción desde Suno (botón Download) y arrástrala a Songcarve."))
                    }
                }
                let wasTemp = playable.path.hasPrefix(fm.temporaryDirectory.path)
                let fileName = try self.store.adoptFile(at: playable, id: id)
                if wasTemp { try? fm.removeItem(at: playable) }

                self.updateRowImport(key, collection: .suno, stage: T("Guardando portada…"), progress: 0.86)
                var artworkName: String?
                if let imageURL = sunoSong.imageURL, let data = await LinkImporter.fetchImageData(from: imageURL) {
                    artworkName = self.store.saveArtwork(data: data, songID: id)
                }
                let localURL = self.store.songsDirectory.appendingPathComponent(fileName)
                let embedded = MetadataReader.read(url: localURL)
                var duration = sunoSong.duration > 0 ? sunoSong.duration : (embedded.duration ?? 0)
                if duration <= 0 {
                    let s = CMTimeGetSeconds(AVURLAsset(url: localURL).duration)
                    if s.isFinite && s > 0 { duration = s }
                }
                let sunoLyrics = sunoSong.lyricsText.flatMap { text -> Lyrics? in
                    let parsed = Lyrics.plain(text, source: "Suno")
                    return parsed.hasText ? parsed : nil
                }
                let newSong = Song(id: id, title: sunoSong.title, artist: sunoSong.artist, duration: duration, fileName: fileName,
                                   artworkFileName: artworkName, sourceURL: "https://suno.com/song/\(sunoSong.id)",
                                   originalFilename: "Suno · \(sunoSong.title)", dateAdded: Date(), isFavorite: false,
                                   transpose: 0, capo: 0, simplify: false, overrides: [:], analysis: nil,
                                   lyrics: sunoLyrics)
                self.insertPreparedSong(newSong)
                self.suno.imports[key] = ImportState(stage: T("Añadida · analizando…"), progress: 1.0, phase: .added, songID: id)
                self.showToast(TF("«%@» añadida desde Suno · analizando…", sunoSong.title))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.suno.imports[key] = ImportState(stage: T("Error"), progress: 0, phase: .failed(message), songID: nil)
            }
        }
    }

    // MARK: Analysis queue

    func enqueueAnalysis(_ id: UUID) {
        guard songs.contains(where: { $0.id == id }) else { return }
        if queue.contains(id) || jobs[id] != nil { return }
        jobs[id] = AnalysisJob(fraction: 0, stage: T("En cola"))
        queue.append(id)
        processNextIfNeeded()
    }

    func reanalyze(_ id: UUID) {
        guard let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        if queue.contains(id) || jobs[id] != nil { return }
        songs[idx].analysis = nil
        songs[idx].overrides = [:]
        if selectedSongID == id {
            loopRange = nil
            player.setLoop(nil)
            player.seek(to: 0)
        }
        save()
        enqueueAnalysis(id)
    }

    private func processNextIfNeeded() {
        guard !processing, !queue.isEmpty else { return }
        let id = queue.removeFirst()
        guard let idx = songs.firstIndex(where: { $0.id == id }) else {
            jobs[id] = nil
            processNextIfNeeded()
            return
        }
        let url = store.audioURL(for: songs[idx])
        processing = true
        jobs[id] = AnalysisJob(fraction: 0.01, stage: T("Leyendo audio…"))
        Task {
            do {
                let analyzer = AnalyzerBox()
                let analysis = try await Task.detached(priority: .userInitiated) { [weak self] in
                    try ChordAnalyzer.analyze(url: url) { fraction, stage in
                        Task { @MainActor in
                            analyzer.forward(id: id, fraction: fraction, stage: stage, to: self)
                        }
                    }
                }.value
                if let i = self.songs.firstIndex(where: { $0.id == id }) {
                    self.songs[i].analysis = analysis
                    let maxBeat = analysis.beats.last ?? 0
                    if self.songs[i].duration <= 0 { self.songs[i].duration = max(maxBeat, 1) }
                    self.songs[i].overrides = self.songs[i].overrides.filter { $0.key >= 0 && $0.key < analysis.chords.count }
                    self.save()
                    if self.selectedSongID == id && !self.player.isPlaying {
                        self.player.updateDuration(max(self.songs[i].duration, maxBeat))
                    }
                }
            } catch {
                let title = self.songs.first(where: { $0.id == id })?.title ?? T("la canción")
                self.errorMessage = TF("No se pudo analizar «%@»: %@", title, error.localizedDescription)
            }
            self.jobs[id] = nil
            self.processing = false
            self.processNextIfNeeded()
        }
    }

    fileprivate func updateJob(_ id: UUID, fraction: Double, stage: String) {
        guard jobs[id] != nil else { return }
        jobs[id] = AnalysisJob(fraction: max(0, min(1, fraction)), stage: stage)
    }

    // MARK: Lyrics

    func lyricsLoadStatus(for id: UUID) -> LyricsLoadStatus? {
        lyricsStatus[id]
    }

    /// Looks up synchronized lyrics (LRCLIB) for a song. Called automatically the first time a song without lyrics is opened.
    private func fetchLyrics(for id: UUID, force: Bool = false) {
        guard let song = songs.first(where: { $0.id == id }) else { return }
        if !force, song.lyrics != nil { return }
        if lyricsStatus[id] == .loading { return }
        lyricsStatus[id] = .loading
        let title = song.title
        let artist = song.artist
        let duration = song.duration
        Task { [weak self] in
            do {
                let result = try await LyricsClient.fetch(title: title, artist: artist, duration: duration)
                guard let self else { return }
                // Ignore a late response if the user already edited/removed the lyrics or refreshed again.
                guard self.lyricsStatus[id] == .loading,
                      let idx = self.songs.firstIndex(where: { $0.id == id }) else { return }
                if let result {
                    self.songs[idx].lyrics = result
                    self.save()
                    self.lyricsStatus[id] = nil
                } else {
                    self.lyricsStatus[id] = .notFound
                }
            } catch {
                guard let self, self.lyricsStatus[id] == .loading else { return }
                self.lyricsStatus[id] = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    /// Re-runs the online lyrics lookup for the selected song (or a specific one).
    func refreshLyrics(for songID: UUID? = nil) {
        guard let id = songID ?? selectedSongID else { return }
        lyricsStatus[id] = nil
        fetchLyrics(for: id, force: true)
    }

    /// Saves manually edited (or fetched) lyrics for the selected song.
    func setLyrics(_ lyrics: Lyrics?) {
        guard let id = selectedSongID else { return }
        updateSelectedSong { $0.lyrics = lyrics }
        lyricsStatus[id] = nil
    }

    /// Shifts the synced lyrics timing by `delta` seconds (positive = lyrics appear later).
    func adjustLyricsOffset(by delta: Double) {
        updateSelectedSong { song in
            guard var lyrics = song.lyrics, lyrics.isSynced else { return }
            lyrics.offset = max(-30, min(30, lyrics.offset + delta))
            song.lyrics = lyrics
        }
    }

    // MARK: Practice settings

    func updateSelectedSong(_ mutate: (inout Song) -> Void) {
        guard let id = selectedSongID, let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&songs[idx])
        save()
    }

    func transpose(by delta: Int) {
        updateSelectedSong { $0.transpose = max(-11, min(11, $0.transpose + delta)) }
    }

    func setTranspose(_ value: Int) {
        updateSelectedSong { $0.transpose = max(-11, min(11, value)) }
    }

    func capo(by delta: Int) {
        updateSelectedSong { $0.capo = max(0, min(11, $0.capo + delta)) }
    }

    func resetKeySettings() {
        updateSelectedSong { $0.transpose = 0; $0.capo = 0 }
    }

    func toggleSimplify() {
        updateSelectedSong { $0.simplify.toggle() }
    }

    // MARK: Chord corrections

    /// Applies a chord chosen in the displayed domain to one or more beats.
    func applyChord(_ displayChord: ChordSymbol, toBeats beats: [Int]) {
        updateSelectedSong { song in
            let sounding = song.soundingChord(fromDisplay: displayChord)
            for beat in beats where beat >= 0 && beat < song.beatCount {
                if song.overrides[beat] == nil, let detected = song.analysis?.chords[beat],
                   let d = ChordSymbol(canonical: detected), d == sounding {
                    continue
                }
                song.overrides[beat] = sounding.canonical
            }
        }
    }

    func resetOverride(beat: Int) {
        updateSelectedSong { $0.overrides[beat] = nil }
    }

    func resetAllOverrides() {
        updateSelectedSong { $0.overrides = [:] }
        showToast(T("Correcciones restablecidas"))
    }

    // MARK: Transport helpers

    func togglePlay() {
        guard let song = selectedSong else { return }
        if player.isPlaying {
            player.togglePlay(countIn: countInEnabled, bpm: song.analysis?.bpm ?? 0, beatsPerBar: song.beatsPerBar)
            return
        }
        guard isLicensed || previewRemainingSeconds > 0.001 else {
            showPaywall = true
            return
        }
        lastPreviewTick = CACurrentMediaTime()
        player.togglePlay(countIn: countInEnabled, bpm: song.analysis?.bpm ?? 0, beatsPerBar: song.beatsPerBar)
    }

    func setRate(_ rate: Double) {
        player.setRate(rate)
    }

    // MARK: License & free preview

    var isLicensed: Bool {
        if case .licensed = licenseStatus { return true }
        return false
    }

    var previewRemainingSeconds: Double {
        max(0, Double(AppConfig.previewSeconds) - previewSecondsUsed)
    }

    var previewRemainingWholeSeconds: Int {
        max(0, Int(ceil(previewRemainingSeconds - 0.0001)))
    }

    func requestSettingsTab(_ tab: SettingsTab) {
        settingsTabRequest = tab
        settingsTabRequestID &+= 1
    }

    private func startPreviewMonitor() {
        lastPreviewTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.previewTick() }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        previewTimer = timer
    }

    /// Accumulates wall-clock listening time while audio plays without a license and stops it at the limit.
    private func previewTick() {
        let now = CACurrentMediaTime()
        let delta = max(0, min(0.25, now - lastPreviewTick))
        lastPreviewTick = now
        guard !isLicensed else { return }
        guard player.isPlaying, !player.isCountingIn, delta > 0 else { return }
        let limit = Double(AppConfig.previewSeconds)
        let updated = min(limit, previewSecondsUsed + delta)
        if updated != previewSecondsUsed {
            previewSecondsUsed = updated
            UserDefaults.standard.set(updated, forKey: AppConfig.previewSecondsUsedKey)
        }
        if updated >= limit - 0.0001 {
            previewSecondsUsed = limit
            UserDefaults.standard.set(limit, forKey: AppConfig.previewSecondsUsedKey)
            player.pause()
            if !showPaywall { showPaywall = true }
        }
    }

    private func startLicenseMaintenance() {
        validateLicenseIfNeeded(force: true)
        licenseActivityObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.validateLicenseIfNeeded(force: false)
            }
        }
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.validateLicenseIfNeeded(force: true) }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        licenseValidatorTimer = timer
    }

    /// Validates a stored Polar license with the API. Automatic checks are throttled to once per hour.
    func validateLicenseIfNeeded(force: Bool = false) {
        guard LicenseManager.hasStoredCredentials else {
            if case .licensed = licenseStatus { licenseStatus = .unlicensed }
            return
        }
        if licenseIsValidating { return }
        if !force, let last = lastLicenseCheck, Date().timeIntervalSince(last) < 3600 { return }
        lastLicenseCheck = Date()
        licenseIsValidating = true
        Task { [weak self] in
            do {
                let info = try await LicenseManager.validateStoredLicense()
                guard let self else { return }
                self.licenseStatus = .licensed(info)
                self.isOfflineGraceActive = false
                self.licenseNotice = nil
                self.licenseIsValidating = false
            } catch {
                guard let self else { return }
                self.handleLicenseValidationFailure(error)
                self.licenseIsValidating = false
            }
        }
    }

    private func handleLicenseValidationFailure(_ error: Error) {
        guard let licenseError = error as? LicenseError else {
            licenseNotice = error.localizedDescription
            return
        }
        switch licenseError {
        case .revoked, .licenseNotActive:
            licenseStatus = .unlicensed
            isOfflineGraceActive = false
            licenseNotice = licenseError.errorDescription
        case .notActivated:
            licenseStatus = .unlicensed
            isOfflineGraceActive = false
            licenseNotice = nil
        case .network, .server(_), .invalidResponse:
            if LicenseManager.hasStoredCredentials && !LicenseManager.needsValidation() {
                if case .licensed = licenseStatus {
                    isOfflineGraceActive = true
                    licenseNotice = T("Sin conexión con Polar. Se usa la última validación guardada (periodo de gracia de 14 días).")
                } else {
                    licenseStatus = LicenseManager.initialStatus()
                    isOfflineGraceActive = true
                    licenseNotice = T("Sin conexión con Polar. Se usa la última validación guardada (periodo de gracia de 14 días).")
                }
            } else if LicenseManager.hasStoredCredentials {
                licenseStatus = .unlicensed
                isOfflineGraceActive = false
                licenseNotice = T("No se pudo validar tu licencia sin conexión y el periodo de gracia de 14 días ha terminado. Conéctate a Internet para revalidar tu licencia.")
            } else {
                licenseStatus = .unlicensed
                isOfflineGraceActive = false
                licenseNotice = nil
            }
        default:
            licenseNotice = licenseError.errorDescription
        }
    }

    @discardableResult
    func activateLicense(_ key: String) async throws -> LicenseInfo {
        let info = try await LicenseManager.activate(key)
        licenseStatus = .licensed(info)
        isOfflineGraceActive = false
        licenseNotice = nil
        lastLicenseCheck = Date()
        return info
    }

    func deactivateLicense() async throws {
        try await LicenseManager.deactivateStoredLicense()
        licenseStatus = .unlicensed
        isOfflineGraceActive = false
        licenseNotice = nil
    }

    // MARK: AI stems (Spleeter 4-stem)

    func stemJob(for id: UUID) -> StemJob? { stemJobs[id] }

    /// Queues on-device AI separation (vocals, drums, bass, other) for a song. Results are cached in the library.
    func startStemSeparation(_ songID: UUID? = nil) {
        guard let id = songID ?? selectedSongID, let song = songs.first(where: { $0.id == id }) else { return }
        guard song.stems == nil else { return }
        guard stemJobs[id] == nil, !stemQueue.contains(id) else { return }
        guard StemSeparator.isAvailable else {
            errorMessage = StemSeparationError.modelMissing.errorDescription
            return
        }
        stemJobs[id] = StemJob(fraction: 0, stage: L10n.t("En cola"), queued: true)
        stemQueue.append(id)
        processNextStemJobIfNeeded()
    }

    func cancelStemSeparation(_ songID: UUID? = nil) {
        guard let id = songID ?? selectedSongID else { return }
        if let task = stemTasks[id] {
            task.cancel()
            return
        }
        if stemQueue.contains(id) {
            stemQueue.removeAll { $0 == id }
            if stemJobs[id]?.queued == true {
                stemJobs[id] = nil
                showToast(L10n.t("Separación cancelada"))
            }
        }
    }

    private func updateStemJob(_ id: UUID, fraction: Double, stage: String) {
        guard stemJobs[id] != nil else { return }
        stemJobs[id] = StemJob(fraction: max(0, min(1, fraction)), stage: stage, queued: false)
    }

    private func processNextStemJobIfNeeded() {
        guard !stemProcessing, !stemQueue.isEmpty else { return }
        let id = stemQueue.removeFirst()
        guard let idx = songs.firstIndex(where: { $0.id == id }) else {
            stemJobs[id] = nil
            processNextStemJobIfNeeded()
            return
        }
        let audioURL = store.audioURL(for: songs[idx])
        let finalDir = store.stemsURL(for: songs[idx])
        let tmpDir = store.stemsDirectory.appendingPathComponent(".tmp-\(id.uuidString)", isDirectory: true)
        stemProcessing = true
        stemJobs[id] = StemJob(fraction: 0.01, stage: L10n.t("Preparando la separación…"))

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let fm = FileManager.default
            do {
                try? fm.removeItem(at: tmpDir)
                let urls = try StemSeparator.separate(url: audioURL, outputDirectory: tmpDir, progress: { fraction, stage in
                    Task { @MainActor in self?.updateStemJob(id, fraction: fraction, stage: stage) }
                }, isCancelled: { Task.isCancelled })

                try? fm.removeItem(at: finalDir)
                try fm.moveItem(at: tmpDir, to: finalDir)
                var files: [String: String] = [:]
                for stem in Stem.allCases {
                    if let url = urls[stem] { files[stem.rawValue] = url.lastPathComponent }
                }
                var stemDuration = 0.0
                if let f = try? AVAudioFile(forReading: finalDir.appendingPathComponent("vocals.m4a")) {
                    stemDuration = Double(f.length) / f.processingFormat.sampleRate
                }
                let set = StemSet(files: files, createdAt: Date(), duration: stemDuration)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if let i = self.songs.firstIndex(where: { $0.id == id }) {
                        self.songs[i].stems = set
                        self.save()
                    }
                    self.finishStemJob(id, outcome: .success(set))
                }
            } catch let error as StemSeparationError {
                try? fm.removeItem(at: tmpDir)
                if case .cancelled = error {
                    await MainActor.run { [weak self] in self?.finishStemJob(id, outcome: .cancelled) }
                } else {
                    let message = error.errorDescription ?? error.localizedDescription
                    await MainActor.run { [weak self] in self?.finishStemJob(id, outcome: .failed(message)) }
                }
            } catch {
                try? fm.removeItem(at: tmpDir)
                let message = error.localizedDescription
                await MainActor.run { [weak self] in self?.finishStemJob(id, outcome: .failed(message)) }
            }
        }
        stemTasks[id] = task
    }

    private enum StemOutcome {
        case success(StemSet)
        case cancelled
        case failed(String)
    }

    private func finishStemJob(_ id: UUID, outcome: StemOutcome) {
        stemTasks[id] = nil
        stemJobs[id] = nil
        switch outcome {
        case .success:
            showToast(L10n.t("Pistas separadas: mezcla voces, batería, bajo y otros"))
            if selectedSongID == id, let song = songs.first(where: { $0.id == id }) {
                activateStems(for: song)
            }
        case .cancelled:
            showToast(L10n.t("Separación cancelada"))
        case .failed(let message):
            errorMessage = message
        }
        stemProcessing = false
        processNextStemJobIfNeeded()
    }

    /// Reloads the player in 4-stem mode for the selected song, keeping position, loop, speed and playback state.
    private func activateStems(for song: Song) {
        guard selectedSongID == song.id, let urls = store.stemURLs(for: song) else { return }
        let time = player.currentTime
        let wasPlaying = player.isPlaying
        let loop = loopRange
        let savedRate = player.rate
        _ = player.loadStems(urls, duration: song.duration)
        player.setRate(savedRate)
        if let loop { player.setLoop(loop) }
        if time > 0.05 { player.seek(to: time) }
        if wasPlaying {
            player.togglePlay(countIn: false, bpm: 0, beatsPerBar: song.beatsPerBar)
        }
    }

    /// Removes the separated stems of a song and returns to the original mix.
    func removeStems(_ songID: UUID? = nil) {
        guard let id = songID ?? selectedSongID, let idx = songs.firstIndex(where: { $0.id == id }) else { return }
        let wasSelected = selectedSongID == id
        let time = player.currentTime
        let wasPlaying = player.isPlaying
        let loop = loopRange
        let savedRate = player.rate
        songs[idx].stems = nil
        try? FileManager.default.removeItem(at: store.stemsURL(for: songs[idx]))
        save()
        if wasSelected {
            _ = player.load(url: store.audioURL(for: songs[idx]), duration: songs[idx].duration)
            player.setRate(savedRate)
            if let loop { player.setLoop(loop) }
            if time > 0.05 { player.seek(to: time) }
            if wasPlaying {
                player.togglePlay(countIn: false, bpm: 0, beatsPerBar: songs[idx].beatsPerBar)
            }
        }
        showToast(L10n.t("Pistas separadas eliminadas"))
    }

    func seek(to time: Double) {
        player.seek(to: max(0, min(player.duration, time)))
    }

    func seekToBeat(_ beat: Int) {
        guard let song = selectedSong, song.beatCount > 0 else { return }
        var index = max(0, min(song.beatCount - 1, beat))
        // Skip padding beats that lie entirely before 0 or after the audio.
        while index < song.beatCount - 1 && song.beatTime(index + 1) <= 0.0001 { index += 1 }
        var t = max(0, song.beatTime(index))
        if t >= song.duration - 0.03 { t = max(0, song.duration - 0.06) }
        player.seek(to: t)
    }

    func stepBar(_ delta: Int) {
        guard let song = selectedSong, song.beatCount > 0 else { return }
        let be = song.beatsPerBar
        let beat = song.beatIndex(at: player.currentTime)
        let bar = beat / be
        let targetBar = max(0, min(song.barCount - 1, bar + delta))
        seekToBeat(targetBar * be)
    }

    func toggleLoop(bar: Int? = nil) {
        guard let song = selectedSong else { return }
        let be = max(1, song.beatsPerBar)
        let targetBar: Int
        if let bar {
            targetBar = bar
        } else {
            targetBar = song.beatIndex(at: player.currentTime) / be
        }
        guard targetBar * be < song.beatCount else { return }
        let startBeat = targetBar * be
        let start = max(0, song.beatTime(startBeat))
        guard song.duration - start > 0.25 else {
            showToast(T("Este compás está fuera del audio"))
            return
        }
        let endBeat = startBeat + be
        let rawEnd: Double
        if endBeat < song.beatCount {
            rawEnd = song.beatTime(endBeat)
        } else {
            rawEnd = song.beatTime(song.beatCount - 1) + song.beatDuration(song.beatCount - 1)
        }
        let end = min(song.duration, rawEnd)
        if let current = loopRange, abs(current.lowerBound - start) < 0.03, abs(current.upperBound - end) < 0.08 {
            clearLoop()
        } else if end - start > 0.1 {
            let range = start...end
            loopRange = range
            player.setLoop(range)
        }
    }

    func clearLoop() {
        loopRange = nil
        player.setLoop(nil)
    }

    // MARK: Export

    private func safeFileName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = raw.components(separatedBy: forbidden).joined(separator: " ")
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(cleaned.prefix(120))
    }

    func exportPDF() {
        guard let song = selectedSong else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.title = T("Exportar hoja de acordes (PDF)")
        let base = safeFileName(song.artist.isEmpty ? song.title : "\(song.artist) - \(song.title)")
        panel.nameFieldStringValue = (base.isEmpty ? "acordes" : base) + ".pdf"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try PDFExporter.writePDF(song: song, to: url)
                showToast(T("PDF exportado"))
            } catch {
                errorMessage = TF("No se pudo exportar el PDF: %@", error.localizedDescription)
            }
        }
    }

    func exportMIDI() {
        guard let song = selectedSong else { return }
        let panel = NSSavePanel()
        if let midiType = UTType(filenameExtension: "mid") {
            panel.allowedContentTypes = [midiType]
        }
        panel.canCreateDirectories = true
        panel.title = T("Exportar acordes como MIDI")
        let base = safeFileName(song.artist.isEmpty ? song.title : "\(song.artist) - \(song.title)")
        panel.nameFieldStringValue = (base.isEmpty ? "acordes" : base) + ".mid"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try MIDIExporter.writeMIDI(song: song, to: url)
                showToast(T("MIDI exportado"))
            } catch {
                errorMessage = TF("No se pudo exportar el MIDI: %@", error.localizedDescription)
            }
        }
    }

    /// Plain-text chord sheet (bars with one cell per beat, change points shown).
    func progressionText(for song: Song) -> String {
        var lines: [String] = []
        lines.append("\(song.title) — \(song.displayArtist)")
        var info: [String] = ["Clave: \(song.keyDisplayName)"]
        if let a = song.analysis { info.append(String(format: "%.0f BPM", a.bpm)) }
        if song.transpose != 0 { info.append("Transporte: \(song.transpose > 0 ? "+" : "")\(song.transpose)") }
        if song.capo != 0 { info.append("Cejilla: \(song.capo)") }
        if song.simplify { info.append("Simplificado") }
        lines.append(info.joined(separator: " · "))
        lines.append("")
        let be = max(1, song.beatsPerBar)
        let flats = song.preferFlatsDisplay
        for bar in 0..<song.barCount {
            var cells: [String] = []
            var any = false
            for b in 0..<be {
                let beat = bar * be + b
                guard beat < song.beatCount else { cells.append("·"); continue }
                if beat > 0 {
                    let cur = song.displayChord(at: beat, preferFlats: flats)
                    let prev = song.displayChord(at: beat - 1, preferFlats: flats)
                    if cur == prev { cells.append("·"); continue }
                }
                let chord = song.displayChord(at: beat, preferFlats: flats)
                if chord.isNone && beat == 0 { cells.append("N.C."); any = true }
                else if chord.isNone && bar > 0 {
                    let prev = song.displayChord(at: beat - 1, preferFlats: flats)
                    if prev.isNone { cells.append("·") } else { cells.append("N.C."); any = true }
                } else { cells.append(chord.name(preferFlats: flats)); any = true }
            }
            if !any && cells.allSatisfy({ $0 == "·" || $0 == "N.C." }) {
                // still print the bar to preserve timing
            }
            lines.append("| " + cells.joined(separator: " ") + " |")
        }
        return lines.joined(separator: "\n")
    }

    func copyProgression() {
        guard let song = selectedSong else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(progressionText(for: song), forType: .string)
        showToast(T("Progresión copiada al portapapeles"))
    }

    // MARK: Toast

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast == message { self?.toast = nil }
        }
    }
}

/// Small helper so detached analysis progress can hop back to the main actor safely.
private final class AnalyzerBox: @unchecked Sendable {
    func forward(id: UUID, fraction: Double, stage: String, to model: AppModel?) {
        Task { @MainActor in
            model?.updateJob(id, fraction: fraction, stage: stage)
        }
    }
}
