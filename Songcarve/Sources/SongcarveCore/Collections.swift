import Foundation

/// User-created organization inside the library: folders and playlists. Both simply hold ordered references
/// to songs; the library's `library.json` format is left untouched for backwards compatibility.
public enum CollectionKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case folder
    case playlist

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .folder: return "Carpeta"
        case .playlist: return "Lista de reproducción"
        }
    }

    public var pluralTitleKey: String {
        switch self {
        case .folder: return "Carpetas"
        case .playlist: return "Listas de reproducción"
        }
    }

    public var icon: String {
        switch self {
        case .folder: return "folder.fill"
        case .playlist: return "music.note.list"
        }
    }
}

public struct SongCollection: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: CollectionKind
    public var songIDs: [UUID]
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, kind: CollectionKind, songIDs: [UUID] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.songIDs = songIDs
        self.createdAt = createdAt
    }

    public func contains(_ songID: UUID) -> Bool { songIDs.contains(songID) }
}
