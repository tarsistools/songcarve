import Foundation
import AVFoundation
import AppKit

/// File-system persistence for the song library. No accounts, no quotas, no cloud.
public final class LibraryStore: @unchecked Sendable {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
        let fm = FileManager.default
        try? fm.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: stemsDirectory, withIntermediateDirectories: true)
    }

    public static func defaultBaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Songcarve", isDirectory: true)
    }

    /// Library folder used by the previous working name "Chordliner" (migrated automatically on first launch).
    public static func previousNameBaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Chordliner", isDirectory: true)
    }

    /// Library folder used by the original v1 name "Acordate" (migrated automatically as a fallback).
    public static func legacyBaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Acordate", isDirectory: true)
    }

    /// Portable library folder: `Songcarve Library` next to the .app (so the app + library can travel on a USB drive).
    public static func portableLibraryURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []
        candidates.append(Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Songcarve Library", isDirectory: true))
        if let exe = Bundle.main.executableURL {
            candidates.append(exe.deletingLastPathComponent().appendingPathComponent("Songcarve Library", isDirectory: true))
        }
        for url in candidates {
            if fm.fileExists(atPath: url.path) {
                if fm.isWritableFile(atPath: url.path) { return url }
            } else if (try? fm.createDirectory(at: url, withIntermediateDirectories: true)) != nil {
                return url
            }
        }
        return nil
    }

    /// Copies an existing library from a legacy folder into `newBase` once, without deleting the original.
    /// Tries the most recent previous name first ("Chordliner"), then the original v1 name ("Acordate").
    public static func migrateLegacyLibraryIfNeeded(to newBase: URL) {
        let fm = FileManager.default
        let newLib = newBase.appendingPathComponent("library.json")
        guard !fm.fileExists(atPath: newLib.path) else { return }
        for legacy in [previousNameBaseURL(), legacyBaseURL()] {
            let legacyLib = legacy.appendingPathComponent("library.json")
            guard fm.fileExists(atPath: legacyLib.path) else { continue }
            guard legacy.standardizedFileURL != newBase.standardizedFileURL else { return }
            try? fm.createDirectory(at: newBase, withIntermediateDirectories: true)
            for item in ["library.json", "Songs", "Artwork", "Stems"] {
                let src = legacy.appendingPathComponent(item)
                let dst = newBase.appendingPathComponent(item)
                if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                    try? fm.copyItem(at: src, to: dst)
                }
            }
            return
        }
    }

    /// Decides where the library lives, in priority order:
    /// 1. Environment override (tests / advanced users), 2. custom folder from Settings,
    /// 3. portable folder next to the app, 4. default Application Support folder (with legacy migration).
    public static func resolveBaseURL() -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["SONGCARVE_LIBRARY_DIR"] ?? env["CHORDLINER_LIBRARY_DIR"] ?? env["ACORDATE_LIBRARY_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let defaults = UserDefaults.standard
        if let custom = defaults.string(forKey: "songcarve.libraryPath"), !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        if defaults.bool(forKey: "songcarve.portable"), let portable = portableLibraryURL() {
            return portable
        }
        let target = defaultBaseURL()
        migrateLegacyLibraryIfNeeded(to: target)
        return target
    }

    public var songsDirectory: URL { baseURL.appendingPathComponent("Songs", isDirectory: true) }
    public var artworkDirectory: URL { baseURL.appendingPathComponent("Artwork", isDirectory: true) }
    public var stemsDirectory: URL { baseURL.appendingPathComponent("Stems", isDirectory: true) }
    public var libraryFile: URL { baseURL.appendingPathComponent("library.json") }
    public var collectionsFile: URL { baseURL.appendingPathComponent("collections.json") }
    public var importsDirectory: URL { baseURL.appendingPathComponent("Imports", isDirectory: true) }

    public func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: songsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: stemsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: importsDirectory, withIntermediateDirectories: true)
    }

    /// Folder holding a song's separated stem files.
    public func stemsURL(for song: Song) -> URL {
        stemsDirectory.appendingPathComponent(song.id.uuidString, isDirectory: true)
    }

    /// Resolves the URLs of all stems of a song if the files exist on disk.
    public func stemURLs(for song: Song) -> [Stem: URL]? {
        guard let set = song.stems else { return nil }
        let dir = stemsURL(for: song)
        var result: [Stem: URL] = [:]
        for stem in Stem.allCases {
            guard let name = set.fileName(for: stem) else { return nil }
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            result[stem] = url
        }
        return result.count == Stem.allCases.count ? result : nil
    }

    // MARK: Library JSON

    public func loadSongs() -> [Song] {
        guard let data = try? Data(contentsOf: libraryFile) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Tolerate older/newer fields by decoding leniently through a wrapper if needed.
        if let songs = try? decoder.decode([Song].self, from: data) {
            return songs
        }
        return []
    }

    public func saveSongs(_ songs: [Song]) throws {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(songs)
        try data.write(to: libraryFile, options: .atomic)
    }

    /// Loads user folders/playlists from `collections.json` (absent in older libraries → empty list).
    public func loadCollections() -> [SongCollection] {
        guard let data = try? Data(contentsOf: collectionsFile) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SongCollection].self, from: data)) ?? []
    }

    public func saveCollections(_ collections: [SongCollection]) throws {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(collections)
        try data.write(to: collectionsFile, options: .atomic)
    }

    // MARK: Files

    public func audioURL(for song: Song) -> URL {
        songsDirectory.appendingPathComponent(song.fileName)
    }

    public func artworkURL(for song: Song) -> URL? {
        guard let name = song.artworkFileName, !name.isEmpty else { return nil }
        let url = artworkDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "aifc", "flac", "caf", "mp4", "m4b", "m4v", "mov", "mp2", "alac"
    ]

    public static func isSupportedAudioExtension(_ ext: String) -> Bool {
        supportedExtensions.contains(ext.lowercased())
    }

    /// Copies audio into the library under a fresh file name. Returns the stored file name.
    public func importAudio(from source: URL, id: UUID) throws -> String {
        ensureDirectories()
        let ext = source.pathExtension.isEmpty ? "audio" : source.pathExtension.lowercased()
        let fileName = "\(id.uuidString).\(ext)"
        let destination = songsDirectory.appendingPathComponent(fileName)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        do {
            try fm.copyItem(at: source, to: destination)
        } catch {
            // Fall back to a coordinated read/write (e.g. iCloud or sandboxed providers).
            let data = try Data(contentsOf: source)
            try data.write(to: destination, options: .atomic)
        }
        return fileName
    }

    /// Moves a downloaded temp file into the library.
    public func adoptFile(at source: URL, id: UUID, preferredExtension: String? = nil) throws -> String {
        ensureDirectories()
        let ext = (preferredExtension ?? source.pathExtension).lowercased()
        let fileName = "\(id.uuidString).\(ext.isEmpty ? "m4a" : ext)"
        let destination = songsDirectory.appendingPathComponent(fileName)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        do {
            try fm.moveItem(at: source, to: destination)
        } catch {
            try fm.copyItem(at: source, to: destination)
        }
        return fileName
    }

    @discardableResult
    public func saveArtwork(data: Data, songID: UUID) -> String? {
        ensureDirectories()
        // Convert anything NSImage understands (webp, png, jpeg…) to JPEG for reliable display.
        var jpeg: Data?
        if let image = NSImage(data: data), let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff) {
            // Downscale to max 800px to keep the library light.
            let maxDim: CGFloat = 800
            let w = CGFloat(rep.pixelsWide), h = CGFloat(rep.pixelsHigh)
            if max(w, h) > maxDim {
                let scale = maxDim / max(w, h)
                let newW = Int(w * scale), newH = Int(h * scale)
                if let resized = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: newW, pixelsHigh: newH,
                                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                  isPlanar: false, colorSpaceName: .deviceRGB,
                                                  bytesPerRow: 0, bitsPerPixel: 0) {
                    NSGraphicsContext.saveGraphicsState()
                    if let gctx = NSGraphicsContext(bitmapImageRep: resized) {
                        NSGraphicsContext.current = gctx
                        image.draw(in: NSRect(x: 0, y: 0, width: newW, height: newH),
                                   from: .zero, operation: .copy, fraction: 1.0)
                        gctx.flushGraphics()
                    }
                    NSGraphicsContext.restoreGraphicsState()
                    jpeg = resized.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
                }
            }
            if jpeg == nil {
                jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
            }
        }
        guard let jpeg else { return nil }
        let name = "\(songID.uuidString).jpg"
        let url = artworkDirectory.appendingPathComponent(name)
        do {
            try jpeg.write(to: url, options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    public func deleteFiles(for song: Song) {
        let fm = FileManager.default
        try? fm.removeItem(at: audioURL(for: song))
        if let art = artworkURL(for: song) { try? fm.removeItem(at: art) }
        try? fm.removeItem(at: stemsURL(for: song))
    }

    public func deleteArtwork(for song: Song) {
        if let name = song.artworkFileName {
            try? FileManager.default.removeItem(at: artworkDirectory.appendingPathComponent(name))
        }
    }

    /// Removes orphan files and returns their count (files in Songs/Artwork not referenced by the library).
    public func cleanupOrphans(referencedSongs: [Song]) -> Int {
        let fm = FileManager.default
        var removed = 0
        let songFiles = Set(referencedSongs.map { $0.fileName })
        let artFiles = Set(referencedSongs.compactMap { $0.artworkFileName })
        if let items = try? fm.contentsOfDirectory(atPath: songsDirectory.path) {
            for item in items where !songFiles.contains(item) {
                if (try? fm.removeItem(at: songsDirectory.appendingPathComponent(item))) != nil { removed += 1 }
            }
        }
        if let items = try? fm.contentsOfDirectory(atPath: artworkDirectory.path) {
            for item in items where !artFiles.contains(item) {
                if (try? fm.removeItem(at: artworkDirectory.appendingPathComponent(item))) != nil { removed += 1 }
            }
        }
        let stemDirs = Set(referencedSongs.map { $0.id.uuidString })
        if let items = try? fm.contentsOfDirectory(atPath: stemsDirectory.path) {
            for item in items where !stemDirs.contains(item) {
                if (try? fm.removeItem(at: stemsDirectory.appendingPathComponent(item))) != nil { removed += 1 }
            }
        }
        if let items = try? fm.contentsOfDirectory(atPath: importsDirectory.path) {
            for item in items {
                try? fm.removeItem(at: importsDirectory.appendingPathComponent(item))
            }
        }
        return removed
    }
}

// MARK: - Embedded metadata

public struct EmbeddedMetadata: Sendable {
    public var title: String?
    public var artist: String?
    public var artworkData: Data?
    public var duration: Double?
}

public enum MetadataReader {

    public static func read(url: URL) -> EmbeddedMetadata {
        let asset = AVURLAsset(url: url)
        var result = EmbeddedMetadata()
        let seconds = CMTimeGetSeconds(asset.duration)
        if seconds.isFinite && seconds > 0 { result.duration = seconds }

        func stringValue(_ items: [AVMetadataItem]) -> String? {
            for item in items {
                if let s = item.value as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return s.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if let s = item.stringValue, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return s.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return nil
        }
        func dataValue(_ items: [AVMetadataItem]) -> Data? {
            for item in items {
                if let d = item.value as? Data, !d.isEmpty { return d }
                if let d = item.dataValue, !d.isEmpty { return d }
            }
            return nil
        }

        let common = asset.commonMetadata
        result.title = stringValue(common.filter { $0.commonKey == .commonKeyTitle })
        result.artist = stringValue(common.filter { $0.commonKey == .commonKeyArtist })
        result.artworkData = dataValue(common.filter { $0.commonKey == .commonKeyArtwork })

        let id3 = asset.metadata(forFormat: .id3Metadata)
        if result.title == nil {
            result.title = stringValue(id3.filter {
                $0.identifier == AVMetadataIdentifier.id3MetadataTitleDescription ||
                ($0.key as? String)?.uppercased().contains("TIT2") == true
            })
        }
        if result.artist == nil {
            result.artist = stringValue(id3.filter {
                $0.identifier == AVMetadataIdentifier.id3MetadataLeadPerformer ||
                $0.identifier == AVMetadataIdentifier.id3MetadataOriginalArtist ||
                $0.identifier == AVMetadataIdentifier.id3MetadataBand ||
                ($0.key as? String)?.uppercased().contains("TPE1") == true
            })
        }
        if result.artworkData == nil {
            result.artworkData = dataValue(id3.filter {
                $0.identifier == AVMetadataIdentifier.id3MetadataAttachedPicture ||
                ($0.key as? String)?.uppercased().contains("APIC") == true
            })
        }

        let iTunes = asset.metadata(forFormat: .iTunesMetadata)
        if result.title == nil {
            result.title = stringValue(iTunes.filter { $0.identifier == AVMetadataIdentifier.iTunesMetadataSongName })
        }
        if result.artist == nil {
            result.artist = stringValue(iTunes.filter { $0.identifier == AVMetadataIdentifier.iTunesMetadataArtist })
        }
        if result.artworkData == nil {
            result.artworkData = dataValue(iTunes.filter { $0.identifier == AVMetadataIdentifier.iTunesMetadataCoverArt })
        }

        // QuickTime metadata fallback.
        if result.title == nil || result.artist == nil {
            let qt = asset.metadata(forFormat: .quickTimeMetadata)
            if result.title == nil { result.title = stringValue(qt.filter { $0.identifier == AVMetadataIdentifier.quickTimeMetadataTitle }) }
            if result.artist == nil { result.artist = stringValue(qt.filter { $0.identifier == AVMetadataIdentifier.quickTimeMetadataArtist }) }
        }
        return result
    }

    /// Derives a tidy "Artist – Title" guess from a file name.
    public static func guessFromFilename(_ fileName: String) -> (artist: String, title: String) {
        var base = (fileName as NSString).deletingPathExtension
        base = base.replacingOccurrences(of: "_", with: " ")
        // Strip leading track numbers like "01 - " or "01. "
        base = base.replacingOccurrences(of: #"^\d{1,3}\s*[-.)]\s*"#, with: "", options: .regularExpression)
        if let range = base.range(of: " - ") {
            let artist = String(base[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(base[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty && !title.isEmpty {
                return (artist, title)
            }
        }
        return ("", base.trimmingCharacters(in: .whitespaces))
    }
}
