import Foundation

// MARK: - Models

public enum SearchSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case youtube
    case soundcloud
    case both

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .youtube: return "YouTube"
        case .soundcloud: return "SoundCloud"
        case .both: return T("Ambas")
        }
    }

    public var icon: String {
        switch self {
        case .youtube: return "play.rectangle.fill"
        case .soundcloud: return "cloud.fill"
        case .both: return "square.stack.3d.up.fill"
        }
    }
}

public struct SearchResult: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var uploader: String
    public var duration: Double
    public var thumbnailURL: URL?
    public var pageURL: URL
    public var source: SearchSource
    public var viewCount: Int?
    public var modelName: String?

    public init(id: String, title: String, artist: String, uploader: String, duration: Double,
                thumbnailURL: URL?, pageURL: URL, source: SearchSource, viewCount: Int? = nil, modelName: String? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.uploader = uploader
        self.duration = duration
        self.thumbnailURL = thumbnailURL
        self.pageURL = pageURL
        self.source = source
        self.viewCount = viewCount
        self.modelName = modelName
    }
}

// MARK: - Online song search (via yt-dlp's ytsearch / scsearch)

public enum SongSearch {

    /// Searches YouTube and/or SoundCloud through yt-dlp. Filters out live streams and very long mixes and removes duplicates.
    public static func search(query: String, source: SearchSource = .youtube, limit: Int = 14) async throws -> [SearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        guard let tool = LinkImporter.findYtDlp() else {
            throw SongcarveError.toolMissing(T("Para buscar canciones online hace falta yt-dlp. Instálalo con: brew install yt-dlp. Mientras tanto puedes añadir tus propios archivos de audio o enlaces directos."))
        }
        switch source {
        case .youtube:
            return try await searchYouTube(tool: tool, query: q, limit: limit)
        case .soundcloud:
            return try await searchSoundCloud(tool: tool, query: q, limit: max(6, limit * 3 / 4))
        case .both:
            async let ytTask = searchOne(tool: tool, query: q, kind: .youtube, limit: limit)
            async let scTask = searchOne(tool: tool, query: q, kind: .soundcloud, limit: max(6, limit * 3 / 4))
            var yt: [SearchResult] = []
            var sc: [SearchResult] = []
            var firstError: Error?
            do { yt = try await ytTask } catch { firstError = error }
            do { sc = try await scTask } catch { if firstError == nil { firstError = error } }
            if yt.isEmpty && sc.isEmpty, let firstError { throw firstError }
            return interleave(yt, sc)
        }
    }

    private static func searchYouTube(tool: String, query: String, limit: Int) async throws -> [SearchResult] {
        try await searchOne(tool: tool, query: query, kind: .youtube, limit: limit)
    }

    private static func searchSoundCloud(tool: String, query: String, limit: Int) async throws -> [SearchResult] {
        try await searchOne(tool: tool, query: query, kind: .soundcloud, limit: limit)
    }

    private static func searchOne(tool: String, query: String, kind: SearchSource, limit: Int) async throws -> [SearchResult] {
        let prefix = kind == .soundcloud ? "scsearch\(limit):" : "ytsearch\(limit):"
        let args = ["-J", "--flat-playlist", "--no-warnings", "--skip-download", "--socket-timeout", "12", prefix + query]
        let result = try await LinkImporter.runProcess(tool, args)
        guard result.status == 0 else {
            let message = friendlySearchError(result.stderr)
            throw SongcarveError.downloadFailed(message)
        }
        guard let json = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any] else {
            throw SongcarveError.downloadFailed(T("El buscador no devolvió resultados válidos."))
        }
        let entries = (json["entries"] as? [[String: Any]]) ?? []
        var results: [SearchResult] = []
        var seen = Set<String>()
        for entry in entries {
            if let r = parseEntry(entry, kind: kind) {
                let key = r.title.lowercased().folding(options: [.diacriticInsensitive], locale: .current) + "|" + r.artist.lowercased()
                if seen.contains(key) { continue }
                seen.insert(key)
                results.append(r)
            }
        }
        return results
    }

    private static func parseEntry(_ e: [String: Any], kind: SearchSource) -> SearchResult? {
        // Skip live / upcoming streams.
        if let live = e["live_status"] as? String, !live.isEmpty, live != "not_live" { return nil }
        if (e["live_status"] as? Bool) == true { return nil }
        guard let id = (e["id"] as? String) ?? (e["id"] as? NSNumber)?.stringValue else { return nil }

        let rawTitle = (e["title"] as? String) ?? L10n.t("Canción")
        let duration = doubleValue(e["duration"]) ?? 0
        if duration > 20 * 60 { return nil }               // skip mixes / albums / 1-hour loops
        if duration > 0 && duration < 35 { return nil }    // skip shorts / snippets

        let uploaderRaw = (e["uploader"] as? String) ?? (e["channel"] as? String) ?? ""
        let uploader = LinkImporter.cleanArtist(uploaderRaw)
        var title = LinkImporter.cleanTitle(rawTitle)
        var artist = uploader
        if !artist.isEmpty {
            if title.lowercased().hasPrefix(artist.lowercased() + " - ") {
                title = String(title.dropFirst(artist.count + 3)).trimmingCharacters(in: .whitespaces)
            }
        } else if let range = rawTitle.range(of: " - ") {
            let a = String(rawTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let t = String(rawTitle[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !a.isEmpty && !t.isEmpty {
                artist = a
                title = LinkImporter.cleanTitle(t)
            }
        }
        if title.isEmpty { title = rawTitle }

        let pageString: String
        var thumbURL: URL?
        switch kind {
        case .soundcloud:
            pageString = (e["webpage_url"] as? String) ?? (e["permalink_url"] as? String) ?? (e["url"] as? String) ?? ""
            if let thumbs = e["thumbnails"] as? [[String: Any]] {
                let preferred = thumbs.first { (($0["id"] as? String) ?? "").contains("300") }
                    ?? thumbs.first { (($0["id"] as? String) ?? "") == "crop" }
                    ?? thumbs.last
                if let s = preferred?["url"] as? String { thumbURL = URL(string: s) }
            }
        default:
            let urlString = (e["webpage_url"] as? String) ?? (e["url"] as? String) ?? "https://www.youtube.com/watch?v=\(id)"
            pageString = urlString
            // Lightweight, reliable thumbnail for lists.
            thumbURL = URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
            if let thumbs = e["thumbnails"] as? [[String: Any]],
               let s = thumbs.first(where: { (($0["id"] as? String) ?? "").contains("medium") })?["url"] as? String,
               let u = URL(string: s) {
                thumbURL = u
            }
        }
        guard let pageURL = URL(string: pageString), let scheme = pageURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }

        let viewCount = (e["view_count"] as? Int) ?? (e["view_count"] as? NSNumber)?.intValue
        return SearchResult(id: "\(kind.rawValue)-\(id)", title: title, artist: artist.isEmpty ? "Artista desconocido" : artist,
                            uploader: uploader, duration: duration, thumbnailURL: thumbURL, pageURL: pageURL,
                            source: kind, viewCount: viewCount)
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private static func interleave(_ a: [SearchResult], _ b: [SearchResult]) -> [SearchResult] {
        var out: [SearchResult] = []
        let maxCount = max(a.count, b.count)
        for i in 0..<maxCount {
            if i < a.count { out.append(a[i]) }
            if i < b.count { out.append(b[i]) }
        }
        return out
    }

    private static func friendlySearchError(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let errorLine = lines.last { $0.hasPrefix("ERROR:") || $0.lowercased().contains("error") } ?? lines.last ?? ""
        if errorLine.lowercased().contains("unable to download") || errorLine.lowercased().contains("timed out") || errorLine.lowercased().contains("network") || errorLine.lowercased().contains("resolve") {
            return T("No se pudo conectar con el buscador. Comprueba tu conexión a Internet e inténtalo de nuevo.")
        }
        if errorLine.lowercased().contains("unsupported url") {
            return T("El buscador no está disponible con la versión instalada de yt-dlp.")
        }
        var msg = errorLine.replacingOccurrences(of: "ERROR: ", with: "")
        if msg.isEmpty { msg = T("No se pudo completar la búsqueda.") }
        if msg.count > 300 { msg = String(msg.prefix(300)) + "…" }
        return msg
    }
}
