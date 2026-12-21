import Foundation

// MARK: - Models

/// Opaque in-memory session returned by a Chordify adapter. It is never persisted or logged.
public struct ChordifySession: Sendable {
    public var token: String
    public var displayName: String?
    public var expiresAt: Date?

    public init(token: String, displayName: String? = nil, expiresAt: Date? = nil) {
        self.token = token
        self.displayName = displayName
        self.expiresAt = expiresAt
    }
}

/// One song from the user's Chordify profile. `pageURL` is the profile/track page; `importURL` is the
/// playable page/audio URL resolved by the adapter for the existing `LinkImporter` pipeline.
public struct ChordifyProfileSong: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var duration: Double
    public var artworkURL: URL?
    public var pageURL: URL
    public var importURL: URL?

    public init(id: String, title: String, artist: String, duration: Double = 0,
                artworkURL: URL? = nil, pageURL: URL, importURL: URL? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.duration = duration
        self.artworkURL = artworkURL
        self.pageURL = pageURL
        self.importURL = importURL
    }
}

// MARK: - Errors

public enum ChordifyImportError: LocalizedError, Equatable, Sendable {
    case termsNotAccepted
    case invalidCredentials
    case twoFactorRequired
    case captchaRequired
    case rateLimited
    case blocked(String?)
    case sessionExpired
    case network(String)
    case apiUnavailable(String)
    case unsupportedContent(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .termsNotAccepted:
            return T("Debes aceptar el aviso de términos de uso antes de iniciar sesión en Chordify.")
        case .invalidCredentials:
            return T("Usuario o contraseña de Chordify no válidos.")
        case .twoFactorRequired:
            return T("Chordify ha pedido verificación en dos pasos (2FA). Completa el acceso manualmente o usa la importación por enlace.")
        case .captchaRequired:
            return T("Chordify ha mostrado un CAPTCHA. Resuélvelo en el navegador o usa la importación manual por enlace.")
        case .rateLimited:
            return T("Chordify ha limitado temporalmente las peticiones. Espera unos minutos o importa las canciones manualmente.")
        case .blocked(let detail):
            if let detail, !detail.isEmpty {
                return TF("El acceso a Chordify está bloqueado o restringido: %@", detail)
            }
            return T("El acceso a Chordify está bloqueado o restringido desde esta red.")
        case .sessionExpired:
            return T("La sesión de Chordify ha caducado o ha cambiado. Vuelve a iniciar sesión.")
        case .network(let message):
            return TF("No se pudo conectar con Chordify: %@", message)
        case .apiUnavailable(let message):
            return message
        case .unsupportedContent(let message):
            return TF("No se puede importar esa canción de Chordify: %@", message)
        case .cancelled:
            return T("Operación cancelada.")
        }
    }
}

// MARK: - Decoupled interface

/// Decoupled Chordify integration boundary. No official, stable, documented public API is bundled with
/// Songcarve, so the app talks only to this interface; an adapter can be supplied in the future without
/// touching the UI or the import pipeline.
public protocol ChordifyImporting: Sendable {
    func signIn(username: String, password: String, termsAccepted: Bool) async throws -> ChordifySession
    func profileSongs(session: ChordifySession) async throws -> [ChordifyProfileSong]
    func importTarget(for song: ChordifyProfileSong, session: ChordifySession) async throws -> URL
}

/// Default production adapter. There is no official documented stable Chordify API in this project or
/// environment, so it refuses to guess undocumented endpoints or scrape the website. The UI still offers
/// the complete guarded flow, explicit error messages and manual link/file import.
public struct ChordifyUnavailableClient: ChordifyImporting {
    public init() {}

    public func signIn(username: String, password: String, termsAccepted: Bool) async throws -> ChordifySession {
        guard termsAccepted else { throw ChordifyImportError.termsNotAccepted }
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            throw ChordifyImportError.invalidCredentials
        }
        throw ChordifyImportError.apiUnavailable(T("Chordify no ofrece una API pública documentada y estable en esta versión. No se ha enviado ninguna credencial. Usa la importación manual por enlace o añade tus archivos de audio."))
    }

    public func profileSongs(session: ChordifySession) async throws -> [ChordifyProfileSong] {
        throw ChordifyImportError.apiUnavailable(T("La lista de canciones del perfil de Chordify necesita un adaptador oficial documentado que no está disponible en esta versión."))
    }

    public func importTarget(for song: ChordifyProfileSong, session: ChordifySession) async throws -> URL {
        throw ChordifyImportError.apiUnavailable(T("La importación directa desde Chordify necesita un adaptador oficial documentado. Usa la importación manual por enlace."))
    }
}
