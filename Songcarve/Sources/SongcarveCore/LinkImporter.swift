import Foundation

public struct LinkMetadata: Sendable {
    public var title: String
    public var artist: String
    public var duration: Double?
    public var thumbnailURL: URL?
    public var sourceURL: String
    public var audioExtension: String?

    public init(title: String, artist: String, duration: Double? = nil, thumbnailURL: URL? = nil,
                sourceURL: String, audioExtension: String? = nil) {
        self.title = title
        self.artist = artist
        self.duration = duration
        self.thumbnailURL = thumbnailURL
        self.sourceURL = sourceURL
        self.audioExtension = audioExtension
    }
}

/// Imports songs from links. Direct audio URLs are fetched with URLSession;
/// every other supported site (YouTube, SoundCloud, Bandcamp, Vimeo…) goes through yt-dlp if installed.
public enum LinkImporter {

    public static let directAudioExtensions: Set<String> = ["mp3", "m4a", "wav", "aiff", "aif", "flac", "aac", "caf", "mp4"]

    // MARK: Tool discovery

    public static func findYtDlp() -> String? {
        let candidates = ["/usr/local/bin/yt-dlp", "/opt/homebrew/bin/yt-dlp", "/usr/bin/yt-dlp",
                          NSHomeDirectory() + "/.local/bin/yt-dlp", NSHomeDirectory() + "/bin/yt-dlp"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) { return path }
        return nil
    }

    public static func findFFmpeg() -> String? {
        let candidates = ["/usr/local/bin/ffmpeg", "/opt/homebrew/bin/ffmpeg", "/usr/bin/ffmpeg"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) { return path }
        return nil
    }

    public static var isYtDlpAvailable: Bool { findYtDlp() != nil }

    public static func isDirectAudioURL(_ url: URL) -> Bool {
        directAudioExtensions.contains(url.pathExtension.lowercased())
    }

    public static func looksLikeURL(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return url.host != nil
    }

    // MARK: Metadata

    public static func fetchMetadata(url: URL, progress: ((String) -> Void)? = nil) async throws -> LinkMetadata {
        let raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = url.host?.lowercased(), host == "suno.com" || host.hasSuffix(".suno.com") {
            throw SongcarveError.toolMissing(T("Suno no permite descargar canciones desde enlaces públicos. Abre la sección «Suno» de Songcarve y conecta tu cuenta para importar tus canciones."))
        }
        if isDirectAudioURL(url) {
            let name = url.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
            let guess = MetadataReader.guessFromFilename(name)
            return LinkMetadata(title: guess.title.isEmpty ? name : guess.title, artist: guess.artist,
                                sourceURL: raw, audioExtension: url.pathExtension.lowercased())
        }
        guard let tool = findYtDlp() else {
            throw SongcarveError.toolMissing(T("Para importar desde YouTube, SoundCloud y similares instala yt-dlp (por ejemplo: brew install yt-dlp). También puedes añadir archivos de audio locales."))
        }
        progress?(L10n.t("Consultando el enlace…"))
        let result = try await runProcess(tool, ["-J", "--no-playlist", "--no-warnings", "--skip-download", raw])
        guard result.status == 0 else {
            throw SongcarveError.downloadFailed(TF("No se pudo leer el enlace: %@", friendlyToolError(result.stderr)))
        }
        guard let json = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any] else {
            throw SongcarveError.downloadFailed(T("El enlace no devolvió información válida."))
        }
        if (json["_type"] as? String) == "playlist" {
            throw SongcarveError.downloadFailed(T("El enlace es una lista de reproducción. Usa el enlace de una sola canción."))
        }
        let info = parseInfo(json, sourceURL: raw)
        return info
    }

    private static func parseInfo(_ json: [String: Any], sourceURL: String) -> LinkMetadata {
        let rawTitle = (json["title"] as? String) ?? (json["fulltitle"] as? String) ?? L10n.t("Canción")
        var artist = ""
        if let a = json["artist"] as? String, !a.isEmpty { artist = a }
        else if let a = json["creator"] as? String, !a.isEmpty { artist = a }
        else if let arr = json["creators"] as? [String], let first = arr.first, !first.isEmpty { artist = first }
        else if let a = json["track"] as? String, !a.isEmpty { artist = a }
        else if let a = json["uploader"] as? String, !a.isEmpty { artist = a }
        else if let a = json["channel"] as? String, !a.isEmpty { artist = a }

        artist = cleanArtist(artist)
        var title = cleanTitle(rawTitle)
        // If the title repeats the artist prefix ("Artist - Song"), drop the prefix.
        if !artist.isEmpty {
            let lowerTitle = title.lowercased(), lowerArtist = artist.lowercased()
            if lowerTitle.hasPrefix(lowerArtist + " - ") {
                title = String(title.dropFirst(artist.count + 3)).trimmingCharacters(in: .whitespaces)
            }
        } else if let range = rawTitle.range(of: " - ") {
            let a = String(rawTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let t = String(rawTitle[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !a.isEmpty && !t.isEmpty { artist = a; title = cleanTitle(t) }
        }
        if title.isEmpty { title = rawTitle }

        var thumbURL: URL?
        if let s = json["thumbnail"] as? String, let u = URL(string: s) { thumbURL = u }
        if thumbURL == nil, let thumbs = json["thumbnails"] as? [[String: Any]] {
            let sorted = thumbs.sorted { (($0["width"] as? Int) ?? 0) < (($1["width"] as? Int) ?? 0) }
            // Prefer a reasonably sized thumbnail instead of the largest possible one.
            let pick = sorted.last(where: { (($0["width"] as? Int) ?? 0) <= 640 }) ?? sorted.first
            if let s = pick?["url"] as? String { thumbURL = URL(string: s) }
        }
        if let u = thumbURL, u.pathExtension.lowercased() == "webp" {
            // YouTube serves WebP thumbnails from /vi_webp/…; the JPEG twin lives under /vi/…jpg.
            let jpgString = u.absoluteString
                .replacingOccurrences(of: "/vi_webp/", with: "/vi/")
                .replacingOccurrences(of: ".webp", with: ".jpg")
            thumbURL = URL(string: jpgString) ?? u
        }
        let duration = (json["duration"] as? Double) ?? (json["duration"] as? Int).map(Double.init)
        return LinkMetadata(title: title, artist: artist, duration: duration, thumbnailURL: thumbURL, sourceURL: sourceURL)
    }

    static func cleanArtist(_ raw: String) -> String {
        var a = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - Topic", " – Topic", "VEVO", " Official"] {
            if a.hasSuffix(suffix) { a = String(a.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces) }
        }
        return a
    }

    static func cleanTitle(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"\s*[\(\[][^\)\]]*(official|oficial|videoclip|video\s*clip|music\s*video|vídeo|video|audio|visualizer|visualiser|lyric|lyrics|letra|remaster|remastered|hd|hq|4k|8k|\bmv\b|\bm\/v\b)[^\)\]]*[\)\]]"#,
            #"\s*[\(\[][^\)\]]*(en vivo|live at|live from|en directo)[^\)\]]*[\)\]]"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(t.startIndex..., in: t)
                t = regex.stringByReplacingMatches(in: t, options: [], range: range, withTemplate: "")
            }
        }
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " -–—|"))
        return t.isEmpty ? raw : t
    }

    // MARK: Download

    /// Downloads audio into `directory` and returns the local file URL. `progress` receives 0...1 and a status line.
    public static func downloadAudio(url: URL, into directory: URL, metadata: LinkMetadata? = nil,
                                     progress: ((Double, String) -> Void)? = nil) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)

        if isDirectAudioURL(url) {
            progress?(0.05, L10n.t("Descargando audio…"))
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw SongcarveError.downloadFailed(TF("El servidor respondió %d.", http.statusCode))
            }
            let ext = url.pathExtension.lowercased()
            let dest = directory.appendingPathComponent("audio.\(ext)")
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: tempURL, to: dest)
            progress?(1.0, "Descarga completada")
            return dest
        }

        guard let tool = findYtDlp() else {
            throw SongcarveError.toolMissing(T("Para importar desde YouTube, SoundCloud y similares instala yt-dlp (por ejemplo: brew install yt-dlp). También puedes añadir archivos de audio locales."))
        }
        // Clear old temp files.
        if let items = try? fm.contentsOfDirectory(atPath: directory.path) {
            for item in items { try? fm.removeItem(at: directory.appendingPathComponent(item)) }
        }
        progress?(0.02, L10n.t("Descargando audio…"))
        let args = [
            "-f", "bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio[ext=wav]/bestaudio",
            "--no-playlist", "--no-warnings", "--newline", "--progress", "--restrict-filenames",
            "-o", directory.appendingPathComponent("audio.%(ext)s").path,
            raw
        ]
        let percentRegex = try? NSRegularExpression(pattern: #"\[download\]\s+([0-9]+(?:\.[0-9]+)?)%"#)
        var lastFraction = 0.0
        let result = try await runProcess(tool, args) { line in
            if let regex = percentRegex {
                let ns = line as NSString
                if let m = regex.firstMatch(in: line, options: [], range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges > 1, let pct = Double(ns.substring(with: m.range(at: 1))) {
                    lastFraction = max(lastFraction, min(1.0, pct / 100.0))
                    // Downloading occupies the first 88% of the overall import.
                    progress?(0.02 + 0.86 * lastFraction, lastFraction >= 1.0 ? L10n.t("Procesando audio…") : L10n.t("Descargando audio…"))
                }
            }
        }
        guard result.status == 0 else {
            throw SongcarveError.downloadFailed(friendlyToolError(result.stderr))
        }
        let items = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).filter { !$0.hasPrefix(".") }
        // Prefer files named audio.*
        let audioFiles = items.filter { $0.hasPrefix("audio.") }
        guard let fileName = (audioFiles.first ?? items.first) else {
            throw SongcarveError.downloadFailed(T("La descarga terminó pero no se encontró el archivo de audio."))
        }
        var fileURL = directory.appendingPathComponent(fileName)
        let ext = fileURL.pathExtension.lowercased()
        progress?(0.9, L10n.t("Procesando audio…"))

        if !LibraryStore.isSupportedAudioExtension(ext) {
            // webm / opus / ogg: convert with ffmpeg if available.
            guard let ffmpeg = findFFmpeg() else {
                throw SongcarveError.unsupportedFormat(TF("La web solo ofreció audio en formato %@, que macOS no reproduce de forma nativa. Instala ffmpeg (brew install ffmpeg) para convertirlo automáticamente, o usa otra fuente.", ext))
            }
            let out = directory.appendingPathComponent("audio.m4a")
            let conv = try await runProcess(ffmpeg, ["-y", "-i", fileURL.path, "-vn", "-c:a", "aac", "-b:a", "192k", out.path])
            guard conv.status == 0, fm.fileExists(atPath: out.path) else {
                throw SongcarveError.downloadFailed(TF("No se pudo convertir el audio descargado: %@", friendlyToolError(conv.stderr)))
            }
            fileURL = out
        }
        progress?(1.0, "Descarga completada")
        return fileURL
    }

    /// Downloads raw image bytes for artwork (never throws; returns nil on failure).
    public static func fetchImageData(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                if ProcessInfo.processInfo.environment["SONGCARVE_DEBUG"] != nil {
                    FileHandle.standardError.write("fetchImageData HTTP \(http.statusCode) for \(url.absoluteString)\n".data(using: .utf8)!)
                }
                return nil
            }
            if data.isEmpty {
                if ProcessInfo.processInfo.environment["SONGCARVE_DEBUG"] != nil {
                    FileHandle.standardError.write("fetchImageData empty data for \(url.absoluteString)\n".data(using: .utf8)!)
                }
                return nil
            }
            return data
        } catch {
            if ProcessInfo.processInfo.environment["SONGCARVE_DEBUG"] != nil {
                FileHandle.standardError.write("fetchImageData error for \(url.absoluteString): \(error)\n".data(using: .utf8)!)
            }
            return nil
        }
    }

    // MARK: Process helper

    private static func friendlyToolError(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let errorLines = lines.filter { $0.hasPrefix("ERROR:") || $0.lowercased().contains("error") }
        var message = errorLines.last ?? lines.last ?? T("Error desconocido")
        if message.hasPrefix("ERROR: ") { message = String(message.dropFirst(7)) }
        // Make common messages friendlier.
        if message.lowercased().contains("unsupported url") {
            return T("La URL no es compatible. Prueba con un enlace de YouTube, SoundCloud o un archivo de audio directo.")
        }
        if message.lowercased().contains("video unavailable") || message.lowercased().contains("private video") {
            return T("El vídeo no está disponible (puede ser privado, haber sido eliminado o tener restricciones regionales).")
        }
        if message.count > 400 { message = String(message.prefix(400)) + "…" }
        return message
    }

    final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = Data()
        func append(_ data: Data) { lock.lock(); storage.append(data); lock.unlock() }
        var data: Data { lock.lock(); defer { lock.unlock() }; return storage }
    }

    static func runProcess(_ executable: String, _ arguments: [String],
                           onLine: ((String) -> Void)? = nil) async throws -> (status: Int32, stdout: Data, stderr: String) {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(status: Int32, stdout: Data, stderr: String), Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            var env = ProcessInfo.processInfo.environment
            let extraPath = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = extraPath + (env["PATH"].map { ":" + $0 } ?? "")
            process.environment = env
            let outPipe = Pipe(), errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            process.standardInput = FileHandle.nullDevice

            let outBox = DataBox(), errBox = DataBox()
            let queue = DispatchQueue(label: "com.taristools.songcarve.process")
            var outLineBuf = Data(), errLineBuf = Data()
            var finished = false

            func consume(_ data: Data, isErr: Bool) {
                // Called on `queue`.
                if isErr { errBox.append(data) } else { outBox.append(data) }
                guard let onLine else { return }
                var buffer = isErr ? errLineBuf : outLineBuf
                buffer.append(data)
                while let idx = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    let lineData = buffer.subdata(in: buffer.startIndex..<idx)
                    buffer.removeSubrange(buffer.startIndex...idx)
                    if !lineData.isEmpty, let line = String(data: lineData, encoding: .utf8) {
                        let cleaned = line.replacingOccurrences(of: #"\u{1B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
                        onLine(cleaned)
                    }
                }
                if isErr { errLineBuf = buffer } else { outLineBuf = buffer }
            }

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                queue.async { consume(data, isErr: false) }
            }
            errPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                queue.async { consume(data, isErr: true) }
            }

            process.terminationHandler = { proc in
                // Drain remaining data, then serialize the finish on `queue`.
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                let restOut = outPipe.fileHandleForReading.readDataToEndOfFile()
                let restErr = errPipe.fileHandleForReading.readDataToEndOfFile()
                queue.async {
                    if finished { return }
                    finished = true
                    consume(restOut, isErr: false)
                    consume(restErr, isErr: true)
                    // Flush partial lines.
                    if let onLine {
                        if !outLineBuf.isEmpty, let l = String(data: outLineBuf, encoding: .utf8) { onLine(l) }
                        if !errLineBuf.isEmpty, let l = String(data: errLineBuf, encoding: .utf8) { onLine(l) }
                    }
                    let stderr = String(data: errBox.data, encoding: .utf8) ?? ""
                    continuation.resume(returning: (proc.terminationStatus, outBox.data, stderr))
                }
            }
            do {
                try process.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                queue.async {
                    if finished { return }
                    finished = true
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
