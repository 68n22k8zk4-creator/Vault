import Foundation
import SwiftData

/// Applies an unpacked, fully verified backup to the vault.
@MainActor
struct BackupRestorer {
    let storage: StorageManager
    let context: ModelContext
    /// Mirrors the vault layout: `staging/Media/...`, `staging/Thumbnails/...`.
    let staging: URL

    private static let swappedDirectories: [VaultDirectory] = [.media, .thumbnails]
    private static let markerName = "STATE"
    private static let committed = "committed"
    private static let previousName = "previous.json"

    // MARK: - Merge

    /// Adds items, folders, categories, playlists, bookmarks (and history) that are not in the vault yet.
    /// Items are matched by id and by content checksum. Returns the number of items added.
    func merge(_ result: BackupEngine.ReadResult) throws -> Int {
        let manifest = result.manifest
        let present = Set(manifest.entries.map(\.path))
        let existingItems = (try? context.fetch(FetchDescriptor<MediaItem>())) ?? []
        let existingIDs = Set(existingItems.map(\.id))
        var existingHashes = Set(existingItems.map(\.sha256).filter { !$0.isEmpty })

        var folders = Dictionary(((try? context.fetch(FetchDescriptor<Folder>())) ?? []).map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        var categories = Dictionary(((try? context.fetch(FetchDescriptor<MediaCategory>())) ?? []).map { ($0.id, $0) },
                                    uniquingKeysWith: { first, _ in first })

        var newFolderIDs = Set<UUID>()
        for record in manifest.folders where folders[record.id] == nil {
            let folder = makeFolder(record)
            context.insert(folder)
            folders[record.id] = folder
            newFolderIDs.insert(record.id)
        }
        for record in manifest.folders where newFolderIDs.contains(record.id) {
            if let parentID = record.parentID, parentID != record.id, let parent = folders[parentID] {
                folders[record.id]?.parent = parent
            }
        }
        for record in manifest.categories where categories[record.id] == nil {
            let category = makeCategory(record)
            context.insert(category)
            categories[record.id] = category
        }

        var moved: [URL] = []
        var added = 0
        do {
            for record in manifest.items {
                guard !existingIDs.contains(record.id), present.contains(record.relativePath) else { continue }
                if !record.sha256.isEmpty && existingHashes.contains(record.sha256) { continue }
                let destination = storage.absoluteURL(forRelativePath: record.relativePath)
                guard !FileManager.default.fileExists(atPath: destination.path) else { continue }
                try move(record.relativePath)
                moved.append(destination)
                var thumbnail: String?
                if let path = record.thumbnailPath, present.contains(path),
                   !FileManager.default.fileExists(atPath: storage.absoluteURL(forRelativePath: path).path) {
                    try move(path)
                    moved.append(storage.absoluteURL(forRelativePath: path))
                    thumbnail = path
                }
                let item = makeItem(record, thumbnail: thumbnail, folders: folders, categories: categories)
                context.insert(item)
                existingHashes.insert(record.sha256)
                added += 1
            }

            let playlists = (try? context.fetch(FetchDescriptor<Playlist>())) ?? []
            let playlistIDs = Set(playlists.map(\.id))
            let validItems = existingIDs.union(manifest.items.map(\.id))
            for record in manifest.playlists where !playlistIDs.contains(record.id) {
                let playlist = Playlist(name: record.name, itemIDs: record.itemIDs.filter(validItems.contains))
                playlist.id = record.id
                playlist.createdAt = record.createdAt
                context.insert(playlist)
            }

            let bookmarks = (try? context.fetch(FetchDescriptor<Bookmark>())) ?? []
            let bookmarkIDs = Set(bookmarks.map(\.id))
            let bookmarkURLs = Set(bookmarks.map(\.urlString))
            for record in manifest.bookmarks where !bookmarkIDs.contains(record.id) && !bookmarkURLs.contains(record.urlString) {
                context.insert(makeBookmark(record))
            }

            let historyIDs = Set(((try? context.fetch(FetchDescriptor<HistoryEntry>())) ?? []).map(\.id))
            for record in manifest.history where !historyIDs.contains(record.id) {
                context.insert(makeHistory(record))
            }

            try context.save()
            return added
        } catch {
            context.rollback()
            moved.forEach(FileStore.removeIfExists)
            throw error
        }
    }

    // MARK: - Replace

    /// The vault becomes exactly the backup. The current files are set aside first and only deleted
    /// after the database was saved; any failure puts everything back.
    func replace(with result: BackupEngine.ReadResult) throws -> Int {
        let manifest = result.manifest
        let present = Set(manifest.entries.map(\.path))
        let fm = FileManager.default
        let old = storage.url(for: .backups).appendingPathComponent("old-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)

        // 1. Swap directories.
        do {
            for directory in Self.swappedDirectories {
                let current = storage.url(for: directory)
                if fm.fileExists(atPath: current.path) {
                    try fm.moveItem(at: current, to: old.appendingPathComponent(directory.rawValue))
                }
                let incoming = staging.appendingPathComponent(directory.rawValue)
                if fm.fileExists(atPath: incoming.path) {
                    try fm.moveItem(at: incoming, to: current)
                }
            }
            try storage.prepare()
        } catch {
            Self.putBack(old: old, storage: storage)
            throw error
        }

        // 2. Swap database records. Deleting and inserting the same unique ids in one save is not
        // reliable, so the old records are removed first; if inserting fails they are rebuilt from
        // an in-memory copy taken here.
        let previous = snapshotCurrent()
        let replaceHistory = !manifest.history.isEmpty
        do {
            // Kept next to the old files so an interrupted restore can be undone at the next launch.
            try BackupJSON.encoder().encode(previous).write(to: old.appendingPathComponent(Self.previousName))
            try deleteEverything(includeHistory: replaceHistory)
            try context.save()
        } catch {
            context.rollback()
            Self.putBack(old: old, storage: storage)
            throw error
        }

        do {
            let count = insert(manifest, present: present)
            try context.save()
            // 3. Committed: the old data can go.
            try? Data(Self.committed.utf8).write(to: old.appendingPathComponent(Self.markerName))
            try? fm.removeItem(at: old)
            return count
        } catch {
            Log.storage.error("Restore failed while saving, putting the previous vault back")
            context.rollback()
            try? deleteEverything(includeHistory: replaceHistory)
            try? context.save()
            _ = insert(previous, present: nil)
            try? context.save()
            Self.putBack(old: old, storage: storage)
            throw error
        }
    }

    private func deleteEverything(includeHistory: Bool) throws {
        try deleteAll(MediaItem.self)
        try deleteAll(Folder.self)
        try deleteAll(MediaCategory.self)
        try deleteAll(Playlist.self)
        try deleteAll(Bookmark.self)
        if includeHistory {
            try deleteAll(HistoryEntry.self)
        }
    }

    /// Current records as plain values (used to undo a failed replace).
    private func snapshotCurrent() -> BackupManifest {
        var manifest = BackupManifest()
        manifest.items = ((try? context.fetch(FetchDescriptor<MediaItem>())) ?? []).map(BackupManifest.Item.init)
        manifest.folders = ((try? context.fetch(FetchDescriptor<Folder>())) ?? []).map(BackupManifest.FolderRecord.init)
        manifest.categories = ((try? context.fetch(FetchDescriptor<MediaCategory>())) ?? []).map(BackupManifest.Category.init)
        manifest.playlists = ((try? context.fetch(FetchDescriptor<Playlist>())) ?? []).map(BackupManifest.PlaylistRecord.init)
        manifest.bookmarks = ((try? context.fetch(FetchDescriptor<Bookmark>())) ?? []).map(BackupManifest.BookmarkRecord.init)
        manifest.history = ((try? context.fetch(FetchDescriptor<HistoryEntry>())) ?? []).map(BackupManifest.HistoryRecord.init)
        return manifest
    }

    /// Inserts every record of `manifest`. With `present`, items whose file is not in the backup are skipped.
    private func insert(_ manifest: BackupManifest, present: Set<String>?) -> Int {
        var folders: [UUID: Folder] = [:]
        for record in manifest.folders {
            let folder = makeFolder(record)
            context.insert(folder)
            folders[record.id] = folder
        }
        for record in manifest.folders {
            if let parentID = record.parentID, parentID != record.id, let parent = folders[parentID] {
                folders[record.id]?.parent = parent
            }
        }
        var categories: [UUID: MediaCategory] = [:]
        for record in manifest.categories {
            let category = makeCategory(record)
            context.insert(category)
            categories[record.id] = category
        }
        var count = 0
        var ids = Set<UUID>()
        for record in manifest.items {
            if let present, !present.contains(record.relativePath) { continue }
            let thumbnail = record.thumbnailPath.flatMap { path in (present?.contains(path) ?? true) ? path : nil }
            context.insert(makeItem(record, thumbnail: thumbnail, folders: folders, categories: categories))
            ids.insert(record.id)
            count += 1
        }
        for record in manifest.playlists {
            let playlist = Playlist(name: record.name, itemIDs: record.itemIDs.filter(ids.contains))
            playlist.id = record.id
            playlist.createdAt = record.createdAt
            context.insert(playlist)
        }
        manifest.bookmarks.forEach { context.insert(makeBookmark($0)) }
        manifest.history.forEach { context.insert(makeHistory($0)) }
        return count
    }

    /// At launch: an `old-*` folder without the commit marker means a replace was interrupted —
    /// the previous files go back in place and, if the database was already cleared, its records too.
    static func recoverInterruptedSwap(storage: StorageManager, context: ModelContext) {
        let fm = FileManager.default
        let base = storage.url(for: .backups)
        guard let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return }
        for old in entries where old.lastPathComponent.hasPrefix("old-") {
            let marker = old.appendingPathComponent(markerName)
            if let text = try? String(contentsOf: marker, encoding: .utf8), text == committed {
                try? fm.removeItem(at: old)
                continue
            }
            Log.storage.error("Recovering an interrupted restore")
            if let data = try? Data(contentsOf: old.appendingPathComponent(previousName)),
               let previous = try? BackupJSON.decoder().decode(BackupManifest.self, from: data) {
                let restorer = BackupRestorer(storage: storage, context: context, staging: old)
                do {
                    try restorer.deleteEverything(includeHistory: !previous.history.isEmpty)
                    try context.save()
                    _ = restorer.insert(previous, present: nil)
                    try context.save()
                } catch {
                    context.rollback()
                    Log.storage.error("Could not rebuild records: \(error.localizedDescription, privacy: .public)")
                }
            }
            putBack(old: old, storage: storage)
        }
    }

    private static func putBack(old: URL, storage: StorageManager) {
        let fm = FileManager.default
        for directory in swappedDirectories {
            let saved = old.appendingPathComponent(directory.rawValue)
            guard fm.fileExists(atPath: saved.path) else { continue }
            let current = storage.url(for: directory)
            try? fm.removeItem(at: current)
            try? fm.moveItem(at: saved, to: current)
        }
        let leftovers = (try? fm.contentsOfDirectory(atPath: old.path)) ?? []
        if leftovers.allSatisfy({ $0 == markerName || $0 == previousName }) {
            try? fm.removeItem(at: old)
        }
        try? storage.prepare()
    }

    // MARK: - Building records

    private func move(_ relativePath: String) throws {
        let source = staging.appendingPathComponent(relativePath)
        let destination = storage.absoluteURL(forRelativePath: relativePath)
        try FileStore.ensureParentExists(of: destination)
        try FileManager.default.moveItem(at: source, to: destination)
    }

    private func deleteAll<T: PersistentModel>(_ type: T.Type) throws {
        for model in try context.fetch(FetchDescriptor<T>()) {
            context.delete(model)
        }
    }

    private func makeFolder(_ record: BackupManifest.FolderRecord) -> Folder {
        let folder = Folder(name: record.name, colorHex: record.colorHex)
        folder.id = record.id
        folder.coverItemID = record.coverItemID
        folder.sortOrder = record.sortOrder
        folder.isHidden = record.isHidden
        folder.isLocked = record.isLocked
        folder.createdAt = record.createdAt
        return folder
    }

    private func makeCategory(_ record: BackupManifest.Category) -> MediaCategory {
        let category = MediaCategory(name: record.name, symbol: record.symbol, colorHex: record.colorHex)
        category.id = record.id
        category.sortOrder = record.sortOrder
        category.createdAt = record.createdAt
        return category
    }

    private func makeItem(
        _ record: BackupManifest.Item, thumbnail: String?,
        folders: [UUID: Folder], categories: [UUID: MediaCategory]
    ) -> MediaItem {
        let item = MediaItem(id: record.id, name: record.name, kind: MediaKind(rawValue: record.kindRaw) ?? .document,
                             relativePath: record.relativePath)
        item.uti = record.uti
        item.byteSize = record.byteSize
        item.sha256 = record.sha256
        item.width = record.width
        item.height = record.height
        item.duration = record.duration
        item.frameRate = record.frameRate
        item.codec = record.codec
        item.createdAt = record.createdAt
        item.importedAt = record.importedAt
        item.thumbnailPath = thumbnail
        item.isFavorite = record.isFavorite
        item.isHidden = record.isHidden
        item.trashedAt = record.trashedAt
        item.playbackPosition = record.playbackPosition
        item.lastViewedAt = record.lastViewedAt
        item.folder = record.folderID.flatMap { folders[$0] }
        item.categories = record.categoryIDs.compactMap { categories[$0] }
        return item
    }

    private func makeBookmark(_ record: BackupManifest.BookmarkRecord) -> Bookmark {
        let bookmark = Bookmark(title: record.title, urlString: record.urlString,
                                isQuickAccess: record.isQuickAccess, sortOrder: record.sortOrder)
        bookmark.id = record.id
        bookmark.folderName = record.folderName
        bookmark.createdAt = record.createdAt
        return bookmark
    }

    private func makeHistory(_ record: BackupManifest.HistoryRecord) -> HistoryEntry {
        let entry = HistoryEntry(urlString: record.urlString, title: record.title)
        entry.id = record.id
        entry.visitedAt = record.visitedAt
        return entry
    }
}
