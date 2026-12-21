import Foundation

// MARK: - LRCLIB client

/// Fetches community-synced lyrics (LRC) from the free, open LRCLIB database (https://lrclib.net).
/// No account or API key is required; requests are only made when the user opens or refreshes a song's lyrics.
public enum LyricsClient {

    public enum FetchError: LocalizedError {
        case network(String)
        case badResponse

        public var errorDescription: String? {
            switch self {
            case .network(let message):
                return TF("No se pudo buscar la letra: %@", message)
            case .badResponse:
                return T("El servicio de letras no respondió correctamente.")
            }
        }
    }

    private struct Candidate {
        var trackName: String
        var artistName: String
        var albumName: String?
        var duration: Double
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool
    }

    /// Searches for lyrics matching title/artist/duration. Prefers synced LRC, then plain lyrics.
    public static func fetch(title: String, artist: String, duration: Double, album: String? = nil) async throws -> Lyrics? {
        let cleanTitle = sanitize(title)
        let cleanArtist = sanitize(artist)
        guard !cleanTitle.isEmpty || !cleanArtist.isEmpty else { return nil }

        var attempts: [(track: String?, artist: String?, q: String?)] = []
        if !cleanTitle.isEmpty {
            attempts.append((cleanTitle, cleanArtist.isEmpty ? nil : cleanArtist, nil))
            if !cleanArtist.isEmpty {
                attempts.append((nil, nil, "\(cleanArtist) \(cleanTitle)"))
            }
        } else {
            attempts.append((nil, nil, cleanArtist))
        }

        var candidates: [Candidate] = []
        var lastError: Error?
        for attempt in attempts {
            do {
                let found = try await search(track: attempt.track, artist: attempt.artist, q: attempt.q)
                candidates.append(contentsOf: found)
                if let best = bestCandidate(in: candidates, title: cleanTitle, artist: cleanArtist, duration: duration),
                   let lyrics = makeLyrics(from: best),
                   lyrics.isSynced,
                   isGoodDuration(best, expected: duration, title: cleanTitle, artist: cleanArtist) {
                    return lyrics
                }
            } catch {
                lastError = error
            }
        }
        let ranked = candidates.sorted {
            score($0, title: cleanTitle, artist: cleanArtist, duration: duration) <
            score($1, title: cleanTitle, artist: cleanArtist, duration: duration)
        }
        for candidate in ranked {
            if let lyrics = makeLyrics(from: candidate) { return lyrics }
        }
        if let lastError, candidates.isEmpty { throw lastError }
        return nil
    }

    private static func makeLyrics(from candidate: Candidate) -> Lyrics? {
        if let synced = candidate.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = Lyrics.parseLRC(synced, source: "LRCLIB")
            if parsed.isSynced { return parsed }
        }
        if let plain = candidate.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = Lyrics.plain(plain, source: "LRCLIB")
            if parsed.hasText || candidate.instrumental { return parsed }
        }
        if candidate.instrumental {
            return Lyrics(lines: [], source: "LRCLIB", instrumental: true)
        }
        return nil
    }

    private static func search(track: String?, artist: String?, q: String?) async throws -> [Candidate] {
        var components = URLComponents(string: "https://lrclib.net/api/search")
        var items: [URLQueryItem] = []
        if let track, !track.isEmpty { items.append(URLQueryItem(name: "track_name", value: track)) }
        if let artist, !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        if let q, !q.isEmpty { items.append(URLQueryItem(name: "q", value: q)) }
        components?.queryItems = items
        guard let url = components?.url else { throw FetchError.badResponse }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Songcarve/2.2 (macOS lyrics lookup)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FetchError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return [] }
        guard (200...299).contains(status) else {
            throw FetchError.network("HTTP \(status)")
        }
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw FetchError.badResponse
        }
        return array.compactMap(parseCandidate)
    }

    private static func parseCandidate(_ obj: [String: Any]) -> Candidate? {
        let track = (obj["trackName"] as? String) ?? ""
        let artist = (obj["artistName"] as? String) ?? ""
        let album = obj["albumName"] as? String
        let duration = doubleValue(obj["duration"]) ?? 0
        let synced = nonEmptyString(obj["syncedLyrics"])
        let plain = nonEmptyString(obj["plainLyrics"])
        let instrumental = (obj["instrumental"] as? Bool) ?? false
        guard !track.isEmpty || synced != nil || plain != nil || instrumental else { return nil }
        return Candidate(trackName: track, artistName: artist, albumName: album, duration: duration,
                         syncedLyrics: synced, plainLyrics: plain, instrumental: instrumental)
    }

    private static func bestCandidate(in candidates: [Candidate], title: String, artist: String,
                                      duration: Double) -> Candidate? {
        guard !candidates.isEmpty else { return nil }
        return candidates.min { score($0, title: title, artist: artist, duration: duration) <
                                 score($1, title: title, artist: artist, duration: duration) }
    }

    private static func score(_ candidate: Candidate, title: String, artist: String, duration: Double) -> Double {
        var score = 0.0
        let hasSynced = candidate.syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let hasPlain = candidate.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if hasSynced { score -= 1000 }
        else if hasPlain { score -= 500 }
        else if candidate.instrumental { score -= 100 }

        if duration > 0, candidate.duration > 0 {
            score += abs(candidate.duration - duration) * 30.0
        }
        let normTitle = normalize(title)
        let normArtist = normalize(artist)
        let candTitle = normalize(candidate.trackName)
        let candArtist = normalize(candidate.artistName)
        if !normTitle.isEmpty, !candTitle.isEmpty, !candTitle.contains(normTitle), !normTitle.contains(candTitle) {
            score += 350
        }
        if !normArtist.isEmpty, !candArtist.isEmpty, !candArtist.contains(normArtist), !normArtist.contains(candArtist) {
            score += 250
        }
        return score
    }

    private static func isGoodDuration(_ candidate: Candidate, expected: Double, title: String, artist: String) -> Bool {
        guard expected > 0, candidate.duration > 0 else { return true }
        return abs(candidate.duration - expected) <= 4.0
    }

    private static func sanitize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func nonEmptyString(_ any: Any?) -> String? {
        guard let s = any as? String else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : s
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }
}
