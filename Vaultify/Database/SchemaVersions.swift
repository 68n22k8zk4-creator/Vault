import Foundation
import SwiftData

/// Schema v1. Every future change adds `VaultSchemaV2` + a migration stage — never edit v1 in place.
enum VaultSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            MediaItem.self,
            Folder.self,
            MediaCategory.self,
            Playlist.self,
            Bookmark.self,
            HistoryEntry.self,
            DownloadRecord.self,
            BackupRecord.self
        ]
    }
}

enum VaultMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [VaultSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

// The app always talks to the current schema through these names.
typealias MediaItem = VaultSchemaV1.MediaItem
typealias Folder = VaultSchemaV1.Folder
typealias MediaCategory = VaultSchemaV1.MediaCategory
typealias Playlist = VaultSchemaV1.Playlist
typealias Bookmark = VaultSchemaV1.Bookmark
typealias HistoryEntry = VaultSchemaV1.HistoryEntry
typealias DownloadRecord = VaultSchemaV1.DownloadRecord
typealias BackupRecord = VaultSchemaV1.BackupRecord
