import Foundation

/// First record of the stream: enough to show "what is inside" before restoring.
struct BackupSummary: Codable {
    var backupID: UUID
    var createdAt: Date
    var appVersion: String
    var schemaVersion: Int
    var itemCount: Int
    var folderCount: Int
    var fileCount: Int
    var plainBytes: Int64
    var includesHistory: Bool
}

/// Last record before `end`: database snapshot + checksums of every file record.
struct BackupManifest: Codable {
    struct Entry: Codable {
        var path: String
        var size: UInt64
        var sha256: String
    }

    struct Item: Codable {
        var id: UUID
        var name: String
        var kindRaw: String
        var uti: String
        var byteSize: Int64
        var sha256: String
        var width: Int
        var height: Int
        var duration: Double
        var frameRate: Double
        var codec: String?
        var createdAt: Date
        var importedAt: Date
        var relativePath: String
        var thumbnailPath: String?
        var isFavorite: Bool
        var isHidden: Bool
        var trashedAt: Date?
        var playbackPosition: Double
        var lastViewedAt: Date?
        var folderID: UUID?
        var categoryIDs: [UUID]
    }

    struct FolderRecord: Codable {
        var id: UUID
        var name: String
        var colorHex: String
        var coverItemID: UUID?
        var sortOrder: Int
        var isHidden: Bool
        var isLocked: Bool
        var createdAt: Date
        var parentID: UUID?
    }

    struct Category: Codable {
        var id: UUID
        var name: String
        var symbol: String
        var colorHex: String
        var sortOrder: Int
        var createdAt: Date
    }

    struct PlaylistRecord: Codable {
        var id: UUID
        var name: String
        var itemIDs: [UUID]
        var createdAt: Date
    }

    struct BookmarkRecord: Codable {
        var id: UUID
        var title: String
        var urlString: String
        var folderName: String?
        var isQuickAccess: Bool
        var sortOrder: Int
        var createdAt: Date
    }

    struct HistoryRecord: Codable {
        var id: UUID
        var urlString: String
        var title: String
        var visitedAt: Date
    }

    var entries: [Entry] = []
    var items: [Item] = []
    var folders: [FolderRecord] = []
    var categories: [Category] = []
    var playlists: [PlaylistRecord] = []
    var bookmarks: [BookmarkRecord] = []
    var history: [HistoryRecord] = []
    var settings: [String: String] = [:]
    /// Raw `folder-locks.json` (salted PIN hashes only).
    var folderLocks: Data?
}

extension BackupManifest.Item {
    init(_ item: MediaItem) {
        self.init(
            id: item.id, name: item.name, kindRaw: item.kindRaw, uti: item.uti, byteSize: item.byteSize,
            sha256: item.sha256, width: item.width, height: item.height, duration: item.duration,
            frameRate: item.frameRate, codec: item.codec, createdAt: item.createdAt, importedAt: item.importedAt,
            relativePath: item.relativePath, thumbnailPath: item.thumbnailPath, isFavorite: item.isFavorite,
            isHidden: item.isHidden, trashedAt: item.trashedAt, playbackPosition: item.playbackPosition,
            lastViewedAt: item.lastViewedAt, folderID: item.folder?.id, categoryIDs: item.categories.map(\.id)
        )
    }
}

extension BackupManifest.FolderRecord {
    init(_ folder: Folder) {
        self.init(
            id: folder.id, name: folder.name, colorHex: folder.colorHex, coverItemID: folder.coverItemID,
            sortOrder: folder.sortOrder, isHidden: folder.isHidden, isLocked: folder.isLocked,
            createdAt: folder.createdAt, parentID: folder.parent?.id
        )
    }
}

extension BackupManifest.Category {
    init(_ category: MediaCategory) {
        self.init(id: category.id, name: category.name, symbol: category.symbol, colorHex: category.colorHex,
                  sortOrder: category.sortOrder, createdAt: category.createdAt)
    }
}

extension BackupManifest.PlaylistRecord {
    init(_ playlist: Playlist) {
        self.init(id: playlist.id, name: playlist.name, itemIDs: playlist.itemIDs, createdAt: playlist.createdAt)
    }
}

extension BackupManifest.BookmarkRecord {
    init(_ bookmark: Bookmark) {
        self.init(id: bookmark.id, title: bookmark.title, urlString: bookmark.urlString, folderName: bookmark.folderName,
                  isQuickAccess: bookmark.isQuickAccess, sortOrder: bookmark.sortOrder, createdAt: bookmark.createdAt)
    }
}

extension BackupManifest.HistoryRecord {
    init(_ entry: HistoryEntry) {
        self.init(id: entry.id, urlString: entry.urlString, title: entry.title, visitedAt: entry.visitedAt)
    }
}

enum BackupJSON {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
