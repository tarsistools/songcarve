import Foundation
import Security

// MARK: - Models

public struct SunoAccountInfo: Sendable, Equatable {
    public var displayName: String?
    public var handle: String?
    public var email: String?
    public var plan: String?
    public var creditsLeft: Int?

    public init(displayName: String? = nil, handle: String? = nil, email: String? = nil, plan: String? = nil, creditsLeft: Int? = nil) {
        self.displayName = displayName
        self.handle = handle
        self.email = email
        self.plan = plan
        self.creditsLeft = creditsLeft
    }

    public var title: String {
        if let d = displayName, !d.isEmpty { return d }
        if let h = handle, !h.isEmpty { return "@\(h)" }
        if let e = email, !e.isEmpty { return e }
        return T("Cuenta de Suno")
    }
}

public struct SunoSong: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var handle: String?
    public var duration: Double
    public var imageURL: URL?
    public var audioURL: URL?
    public var createdAt: Date?
    public var tags: String?
    public var modelName: String?
    public var isPublic: Bool
    /// Lyrics returned by Suno's metadata (plain text, usually without timestamps).
    public var lyricsText: String?

    public init(id: String, title: String, artist: String, handle: String? = nil, duration: Double,
                imageURL: URL? = nil, audioURL: URL? = nil, createdAt: Date? = nil, tags: String? = nil,
                modelName: String? = nil, isPublic: Bool = false, lyricsText: String? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.handle = handle
        self.duration = duration
        self.imageURL = imageURL
        self.audioURL = audioURL
        self.createdAt = createdAt
        self.tags = tags
        self.modelName = modelName
        self.isPublic = isPublic
        self.lyricsText = lyricsText
    }
}

public enum SunoConnectionError: LocalizedError {
    case invalidToken
    case sessionExpired
    case network(String)
    case http(Int, String)
    case notConnected
    case noAudio(String)

    public var errorDescription: String? {
        switch self {
        case .invalidToken:
            return T("La sesión de Suno no es válida o ha caducado. Vuelve a iniciar sesión en Suno para conectar tu cuenta.")
        case .sessionExpired:
            return T("Suno ha rechazado la sesión (puede haber caducado o haber cambiado su plataforma). Pulsa «Actualizar» o vuelve a conectar tu cuenta.")
        case .network(let m):
            return TF("No se pudo conectar con Suno: %@", m)
        case .http(let code, let snippet):
            return TF("Suno respondió con un error (%d). %@", code, snippet)
        case .notConnected:
            return T("Conecta primero tu cuenta de Suno.")
        case .noAudio(let m):
            return m
        }
    }
}

// MARK: - Keychain

/// Stores the Suno session token in the macOS Keychain (never in plain text files).
public enum SunoKeychain {
    private static let service = "com.taristools.songcarve.suno"
    private static let account = "client-token"

    @discardableResult
    public static func save(token: String) -> Bool {
        guard let data = token.data(using: .utf8) else { return false }
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrLabel as String: "Songcarve · Suno session",
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    public static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Suno client

/// Experimental connection to the user's own Suno account.
/// Suno has no public developer API: this uses the same Clerk session flow as the Suno web app
/// (the `__client` session cookie is exchanged for a short-lived JWT that authorizes studio-api requests).
public enum SunoClient {

    private static let apiBase = "https://studio-api.prod.suno.com"
    private static let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    // MARK: Token helpers

    /// Accepts a raw `__client` value, `__client=…`, or a full Cookie header and returns the token value.
    public static func normalizeClientToken(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.lowercased().hasPrefix("cookie:") {
            s = String(s.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let range = s.range(of: "__client=") {
            var value = String(s[range.upperBound...])
            if let semi = value.firstIndex(of: ";") { value = String(value[..<semi]) }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            return value.count >= 20 ? value : nil
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if s.count >= 20 && !s.contains(" ") && !s.contains("\n") && !s.contains(";") {
            return s
        }
        return nil
    }

    static func jwtPayload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    public static func deviceID() -> String {
        let key = "songcarve.suno.deviceID"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty { return existing }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    // MARK: Clerk session → JWT

    public struct Session {
        public var clientToken: String
        public var jwt: String
        public var issuer: String
    }

    public static func mintSession(clientToken: String) async throws -> Session {
        let payload = jwtPayload(clientToken) ?? [:]
        let rawIssuer = (payload["iss"] as? String) ?? "https://auth.suno.com"
        let issuer = rawIssuer.hasSuffix("/") ? String(rawIssuer.dropLast()) : rawIssuer
        let ua = browserUA

        // 1) Ask Clerk for the client's sessions (validates the token and gives the active session id).
        var sessionID: String? = (payload["sid"] as? String) ?? (payload["last_active_session_id"] as? String)
        if let url = URL(string: "\(issuer)/v1/client?_clerk_js_version=5.117.0") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(clientToken, forHTTPHeaderField: "Authorization")
            req.setValue("__client=\(clientToken)", forHTTPHeaderField: "Cookie")
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await perform(req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || status == 403 || status == 404 {
                throw SunoConnectionError.invalidToken
            }
            if status == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let root = (obj["response"] as? [String: Any]) ?? obj
                let client = (root["client"] as? [String: Any]) ?? (obj["client"] as? [String: Any]) ?? root
                if let last = client["last_active_session_id"] as? String, !last.isEmpty {
                    sessionID = last
                } else if let sessions = client["sessions"] as? [[String: Any]] {
                    if let active = sessions.last, let id = active["id"] as? String { sessionID = id }
                }
            } else if status != 200 {
                throw SunoConnectionError.http(status, snippet(data))
            }
        }
        guard let sid = sessionID, !sid.isEmpty else { throw SunoConnectionError.invalidToken }

        // 2) Exchange the session for a short-lived JWT.
        guard let url = URL(string: "\(issuer)/v1/client/sessions/\(sid)/tokens?_clerk_js_version=5.117.0") else {
            throw SunoConnectionError.invalidToken
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.httpBody = Data("{}".utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(clientToken, forHTTPHeaderField: "Authorization")
        req.setValue("__client=\(clientToken)", forHTTPHeaderField: "Cookie")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await perform(req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 || status == 404 || status == 422 {
            throw SunoConnectionError.invalidToken
        }
        guard status == 200 else { throw SunoConnectionError.http(status, snippet(data)) }
        var jwt: String?
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            jwt = (obj["jwt"] as? String) ?? ((obj["response"] as? [String: Any])?["jwt"] as? String)
        }
        if jwt == nil, let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           text.split(separator: ".").count == 3 {
            jwt = text.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        guard let jwt, jwt.count > 20 else { throw SunoConnectionError.invalidToken }
        return Session(clientToken: clientToken, jwt: jwt, issuer: issuer)
    }

    // MARK: Studio API

    static func studioRequest(path: String, jwt: String, deviceID: String, method: String = "GET", body: Data? = nil) -> URLRequest? {
        guard let url = URL(string: apiBase + path) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        req.httpBody = body
        req.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
        req.setValue("https://suno.com", forHTTPHeaderField: "Origin")
        req.setValue("https://suno.com/", forHTTPHeaderField: "Referer")
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(deviceID, forHTTPHeaderField: "device-id")
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        let inner = "{\"timestamp\":\(ms)}".data(using: .utf8)?.base64EncodedString() ?? ""
        req.setValue("{\"token\":\"\(inner)\"}", forHTTPHeaderField: "browser-token")
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return req
    }

    /// Validates the token (via Clerk) and returns account details. Billing info is best-effort.
    public static func fetchAccount(clientToken: String) async throws -> (info: SunoAccountInfo, session: Session) {
        let session = try await mintSession(clientToken: clientToken)
        var info = SunoAccountInfo()
        let claims = jwtPayload(session.jwt) ?? [:]
        if let email = claims["email"] as? String { info.email = email }
        let device = deviceID()
        if let req = studioRequest(path: "/api/billing/info/", jwt: session.jwt, deviceID: device) {
            do {
                let (data, response) = try await perform(req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 401 || status == 403 {
                    // The feed might still work with a different endpoint, so only treat 401 as expiry here.
                    if status == 401 { throw SunoConnectionError.sessionExpired }
                } else if status == 200, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let credits = intValue(obj["total_credits_left"]) { info.creditsLeft = credits }
                    if let plan = obj["subscription_type"] as? String, !plan.isEmpty { info.plan = prettifyPlan(plan) }
                    else if let plan = obj["plan"] as? String, !plan.isEmpty { info.plan = prettifyPlan(plan) }
                    else if let p = obj["plan"] as? [String: Any], let name = p["name"] as? String { info.plan = prettifyPlan(name) }
                }
            } catch let e as SunoConnectionError {
                if case .sessionExpired = e { throw e }
            } catch {
                // Billing is optional; ignore network hiccups here.
            }
        }
        return (info, session)
    }

    private static func prettifyPlan(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("pro") && lower.contains("premier") { return "Pro Premier" }
        if lower.contains("pro") { return "Pro" }
        if lower.contains("premier") { return "Premier" }
        if lower.contains("free") || lower.contains("basic") { return "Free" }
        return raw.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// Fetches one page of the user's song library.
    public static func fetchSongs(clientToken: String, page: Int = 0) async throws -> (songs: [SunoSong], hasMore: Bool) {
        let session = try await mintSession(clientToken: clientToken)
        return try await fetchSongs(jwt: session.jwt, page: page)
    }

    /// Same as above with an already-minted JWT (also used for the short-lived `__session` fallback).
    public static func fetchSongs(jwt: String, page: Int = 0) async throws -> (songs: [SunoSong], hasMore: Bool) {
        let device = deviceID()
        var lastError: Error?
        for path in ["/api/feed/v2?page=\(page)", "/api/feed/?page=\(page)"] {
            guard let req = studioRequest(path: path, jwt: jwt, deviceID: device) else { continue }
            do {
                let (data, response) = try await perform(req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 401 || status == 403 {
                    throw SunoConnectionError.sessionExpired
                }
                if status == 404 || status == 405 {
                    lastError = SunoConnectionError.http(status, snippet(data))
                    continue
                }
                guard status == 200 else {
                    throw SunoConnectionError.http(status, snippet(data))
                }
                let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
                var clips: [[String: Any]] = []
                if let c = obj["clips"] as? [[String: Any]] { clips = c }
                else if let c = obj["data"] as? [[String: Any]] { clips = c }
                else if let c = obj["songs"] as? [[String: Any]] { clips = c }
                else if let d = obj["data"] as? [String: Any], let c = d["clips"] as? [[String: Any]] { clips = c }

                let songs = clips.compactMap { parseClip($0) }
                let hasMore: Bool
                if let hm = obj["has_more"] as? Bool { hasMore = hm }
                else if let d = obj["data"] as? [String: Any], let hm = d["has_more"] as? Bool { hasMore = hm }
                else { hasMore = clips.count >= 20 }
                return (songs, hasMore && clips.count > 0)
            } catch let e as SunoConnectionError {
                if case .http = e { lastError = e; continue }
                throw e
            }
        }
        throw lastError ?? SunoConnectionError.http(404, T("No se encontró el feed de canciones."))
    }

    static func parseClip(_ c: [String: Any]) -> SunoSong? {
        guard let id = (c["id"] as? String) ?? (c["id"] as? NSNumber)?.stringValue, !id.isEmpty else { return nil }
        if let status = c["status"] as? String, !status.isEmpty, status != "complete" { return nil }
        if (c["is_trashed"] as? Bool) == true { return nil }
        let meta = (c["metadata"] as? [String: Any]) ?? [:]
        let title = nonEmpty(c["title"] as? String) ?? nonEmpty(meta["title"] as? String) ?? L10n.t("Canción de Suno")
        let display = nonEmpty(c["display_name"] as? String)
        let handle = nonEmpty(c["handle"] as? String)
        let artist = display ?? handle.map { "@\($0)" } ?? "Suno"
        let duration = doubleValue(meta["duration"]) ?? doubleValue(c["duration"]) ?? 0
        let imageStr = nonEmpty(c["image_large_url"] as? String) ?? nonEmpty(c["image_url"] as? String) ?? nonEmpty(meta["image_url"] as? String)
        var audioStr = nonEmpty(c["audio_url"] as? String)
        if let a = audioStr, a.contains("/forbidden") { audioStr = nil }
        if audioStr == nil, let media = c["media_urls"] as? [[String: Any]] {
            if let u = media.first(where: { ($0["delivery"] as? String) == "progressive" })?["url"] as? String { audioStr = u }
            else if let u = media.first?["url"] as? String { audioStr = u }
        }
        let created = parseISODate(c["created_at"] as? String)
        let tags = nonEmpty(meta["tags"] as? String)
        let model = nonEmpty(c["model_name"] as? String) ?? nonEmpty(c["major_model_version"] as? String)
        let isPublic = (c["is_public"] as? Bool) ?? false
        let rawLyrics = nonEmpty(meta["lyrics"] as? String) ?? nonEmpty(meta["prompt"] as? String)
        // `prompt` is sometimes just a short style description; only keep it when it looks like actual lyrics.
        let lyricsText: String? = rawLyrics.flatMap { text in
            let hasLineBreak = text.contains("\n")
            let hasSectionTag = text.contains("[") && text.contains("]") && text.count > 30
            return (hasLineBreak || hasSectionTag) ? text : nil
        }
        return SunoSong(id: id, title: title, artist: artist, handle: handle, duration: duration,
                        imageURL: imageStr.flatMap { URL(string: $0) }, audioURL: audioStr.flatMap { URL(string: $0) },
                        createdAt: created, tags: tags, modelName: model, isPublic: isPublic, lyricsText: lyricsText)
    }

    /// Downloads a song's audio URL using a fresh session JWT. Returns the downloaded temp file URL.
    public static func downloadAudio(song: SunoSong, clientToken: String, into directory: URL,
                                     progress: ((Double, String) -> Void)? = nil) async throws -> URL {
        progress?(0.08, L10n.t("Abriendo sesión de Suno…"))
        let session = try await mintSession(clientToken: clientToken)
        return try await downloadAudio(song: song, jwt: session.jwt, into: directory, progress: progress)
    }

    /// Same as above but with an already-minted JWT (used for the short-lived `__session` fallback).
    public static func downloadAudio(song: SunoSong, jwt: String, into directory: URL,
                                     progress: ((Double, String) -> Void)? = nil) async throws -> URL {
        guard let audioURL = song.audioURL else {
            throw SunoConnectionError.noAudio(TF("Suno no ha devuelto un enlace de audio para «%@». Descárgala desde Suno (botón Download) y arrástrala a Songcarve.", song.title))
        }
        let session = Session(clientToken: "", jwt: jwt, issuer: "")
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let cleanTitle = song.title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.prefix(5).joined(separator: "-")
        let ext = audioURL.pathExtension.isEmpty ? "mp3" : audioURL.pathExtension.lowercased()
        let dest = directory.appendingPathComponent("suno-\(cleanTitle.isEmpty ? song.id : cleanTitle).\(ext)")
        try? fm.removeItem(at: dest)

        var req = URLRequest(url: audioURL)
        req.timeoutInterval = 120
        req.setValue("Bearer \(session.jwt)", forHTTPHeaderField: "Authorization")
        req.setValue("https://suno.com", forHTTPHeaderField: "Origin")
        req.setValue("https://suno.com/", forHTTPHeaderField: "Referer")
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        progress?(0.2, L10n.t("Descargando audio de Suno…"))
        let (tempURL, response) = try await URLSession.shared.download(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw SunoConnectionError.sessionExpired
        }
        guard (200...299).contains(status) else {
            let data = (try? Data(contentsOf: tempURL)) ?? Data()
            throw SunoConnectionError.http(status, snippet(data))
        }
        let size = (try? fm.attributesOfItem(atPath: tempURL.path)[.size] as? Int) ?? 0
        if size < 20_000 {
            throw SunoConnectionError.noAudio(TF("Suno devolvió un archivo de audio vacío o protegido para «%@». Descárgala desde Suno (botón Download) y arrástrala a Songcarve.", song.title))
        }
        try fm.moveItem(at: tempURL, to: dest)
        progress?(0.9, "Audio descargado")
        return dest
    }

    // MARK: Utilities

    private static func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch {
            throw SunoConnectionError.network(error.localizedDescription)
        }
    }

    private static func snippet(_ data: Data) -> String {
        guard let text = String(data: data, encoding: .utf8) else { return "" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let detail = obj["detail"] as? String {
            return String(detail.prefix(160))
        }
        return String(trimmed.prefix(160))
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String { return Int(s) }
        return nil
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private static func parseISODate(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: s)
    }
}
