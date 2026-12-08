import Foundation
import SwiftData
import CryptoKit

/// Bumped (at most a few times per second) after saves. Screens that derive lists from the whole library
/// recompute only when this changes, instead of on every redraw.
@MainActor
@Observable
final class ChangeCounter {
    private(set) var value = 0
    @ObservationIgnored private var pending = false

    func bump() {
        guard !pending else { return }
        pending = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            pending = false
            value &+= 1
        }
    }
}

/// All changes to files, folders and categories go through here (main actor, one ModelContext).
@MainActor
final class MediaRepository {
    private enum Keys {
        static let trashDays = "vaultify.trashDays"
    }

    let storage: StorageManager
    let security: SecurityManager
    let thumbnails: ThumbnailService
    let context: ModelContext
    let changes = ChangeCounter()

    /// Folder stats and cover items are cached per change revision (the folder grid asked for them on every redraw).
    private var statsCache: [UUID: (count: Int, bytes: Int64)] = [:]
    private var coverCache: [UUID: [MediaItem]] = [:]
    private var cacheRevision = -1

    /// Items larger than this count as "Large files".
    nonisolated static let largeFileThreshold: Int64 = 100 * 1024 * 1024
    /// Items imported within this window count as "Recent".
    nonisolated static let recentWindow: TimeInterval = 30 * 24 * 3600

    init(storage: StorageManager, security: SecurityManager, thumbnails: ThumbnailService, context: ModelContext) {
        self.storage = storage
        self.security = security
        self.thumbnails = thumbnails
        self.context = context
    }

    func requireKey() throws -> SymmetricKey {
        guard let key = security.masterKey else { throw VaultError.vaultLocked }
        return key
    }

    func save() {
        do {
            try context.save()
        } catch {
            Log.database.error("Save failed: \(error.localizedDescription, privacy: .public)")
        }
        statsCache.removeAll()
        coverCache.removeAll()
        changes.bump()
    }

    private func validateCaches() {
        if cacheRevision != changes.value {
            statsCache.removeAll()
            coverCache.removeAll()
            cacheRevision = changes.value
        }
    }

    /// Up to 4 latest visual items directly in the folder (for its cover mosaic).
    func coverItems(for folder: Folder) -> [MediaItem] {
        validateCaches()
        if let cached = coverCache[folder.id] { return cached }
        let items = folder.items
            .filter { $0.trashedAt == nil && $0.kind != .document }
            .sorted { $0.importedAt > $1.importedAt }
        let result: [MediaItem]
        if let coverID = folder.coverItemID, let cover = items.first(where: { $0.id == coverID }) {
            result = [cover]
        } else {
            result = Array(items.prefix(4))
        }
        coverCache[folder.id] = result
        return result
    }

    func fileURL(for item: MediaItem) -> URL {
        storage.absoluteURL(forRelativePath: item.relativePath)
    }

    // MARK: - Items

    /// If every item is already a favorite, removes the mark; otherwise marks all.
    func toggleFavorite(_ items: [MediaItem]) {
        let makeFavorite = !items.allSatisfy(\.isFavorite)
        items.forEach { $0.isFavorite = makeFavorite }
        save()
    }

    func setHidden(_ items: [MediaItem], hidden: Bool) {
        items.forEach { $0.isHidden = hidden }
        save()
    }

    func move(_ items: [MediaItem], to folder: Folder?) {
        items.forEach { $0.folder = folder }
        save()
    }

    func add(_ category: MediaCategory, to items: [MediaItem]) {
        for item in items where !item.categories.contains(where: { $0.id == category.id }) {
            item.categories.append(category)
        }
        save()
    }

    func remove(_ category: MediaCategory, from items: [MediaItem]) {
        for item in items {
            item.categories.removeAll { $0.id == category.id }
        }
        save()
    }

    func rename(_ item: MediaItem, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        item.name = trimmed
        save()
    }

    /// Playback positions are written often (open, pause, close); they're saved a few seconds later in one go
    /// instead of immediately, so opening and closing a video no longer triggers a library-wide refresh.
    func recordPlayback(_ item: MediaItem, position: Double) {
        guard !security.privateViewing else { return }
        item.playbackPosition = position
        item.lastViewedAt = Date()
        saveSoon()
    }

    private var pendingSave: Task<Void, Never>?

    /// Saves after a short pause; several calls in a row become one save.
    func saveSoon(after seconds: Double = 4) {
        pendingSave?.cancel()
        pendingSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.context.hasChanges else { return }
            do { try self.context.save() } catch {
                Log.database.error("Deferred save failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    struct SmartCounts {
        var favorites = 0, recent = 0, large = 0, hidden = 0, trash = 0
    }

    private var smartCountsCache: SmartCounts?
    private var smartCountsRevision = -1

    /// Counts for the smart tiles in Folders — counted by the database, cached per change.
    func smartCounts() -> SmartCounts {
        if let cached = smartCountsCache, smartCountsRevision == changes.value { return cached }
        let recentLimit = Date().addingTimeInterval(-Self.recentWindow)
        let large = Self.largeFileThreshold
        func count(_ predicate: Predicate<MediaItem>) -> Int {
            (try? context.fetchCount(FetchDescriptor<MediaItem>(predicate: predicate))) ?? 0
        }
        let result = SmartCounts(
            favorites: count(#Predicate { $0.trashedAt == nil && $0.isFavorite && !$0.isHidden }),
            recent: count(#Predicate { $0.trashedAt == nil && $0.importedAt >= recentLimit && !$0.isHidden }),
            large: count(#Predicate { $0.trashedAt == nil && $0.byteSize >= large && !$0.isHidden }),
            hidden: count(#Predicate { $0.trashedAt == nil && $0.isHidden }),
            trash: count(#Predicate { $0.trashedAt != nil })
        )
        smartCountsCache = result
        smartCountsRevision = changes.value
        return result
    }

    // MARK: - Trash

    func trash(_ items: [MediaItem]) {
        let now = Date()
        items.forEach { $0.trashedAt = now }
        save()
    }

    func restore(_ items: [MediaItem]) {
        items.forEach { $0.trashedAt = nil }
        save()
    }

    /// Removes the record first, then the encrypted file and thumbnail. A crash in between leaves only
    /// an orphan file, which the integrity check removes — never a record pointing to nothing.
    func deletePermanently(_ items: [MediaItem]) {
        let paths = items.map { ($0.relativePath, $0.thumbnailPath) }
        items.forEach { context.delete($0) }
        save()
        for (file, thumbnail) in paths {
            FileStore.removeIfExists(storage.absoluteURL(forRelativePath: file))
            thumbnails.remove(path: thumbnail)
        }
    }

    func emptyTrash() {
        let descriptor = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.trashedAt != nil })
        let items = (try? context.fetch(descriptor)) ?? []
        deletePermanently(items)
    }

    /// 0 = never. Default: 30 days.
    var trashRetentionDays: Int {
        get { UserDefaults.standard.object(forKey: Keys.trashDays) as? Int ?? 30 }
        set { UserDefaults.standard.set(newValue, forKey: Keys.trashDays) }
    }

    func purgeExpiredTrash() {
        let days = trashRetentionDays
        guard days > 0 else { return }
        let limit = Date().addingTimeInterval(-Double(days) * 24 * 3600)
        let descriptor = FetchDescriptor<MediaItem>(predicate: #Predicate { item in
            item.trashedAt != nil
        })
        let expired = ((try? context.fetch(descriptor)) ?? []).filter { ($0.trashedAt ?? .distantFuture) < limit }
        if !expired.isEmpty {
            deletePermanently(expired)
            Log.storage.info("Purged \(expired.count) expired trash items")
        }
    }

    // MARK: - Folders

    @discardableResult
    func createFolder(name: String, colorHex: String, parent: Folder?) -> Folder {
        let folder = Folder(name: name.trimmingCharacters(in: .whitespacesAndNewlines), colorHex: colorHex, parent: parent)
        folder.sortOrder = (parent?.children.count ?? 0)
        context.insert(folder)
        save()
        return folder
    }

    func update(_ folder: Folder, name: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { folder.name = trimmed }
        folder.colorHex = colorHex
        save()
    }

    func setCover(_ folder: Folder, item: MediaItem?) {
        folder.coverItemID = item?.id
        save()
    }

    func setFolderFlags(_ folder: Folder, hidden: Bool, locked: Bool) {
        folder.isHidden = hidden
        folder.isLocked = locked
        save()
    }

    /// Moves a folder; refuses to move it into itself or its own subfolder.
    @discardableResult
    func move(_ folder: Folder, to parent: Folder?) -> Bool {
        if let parent, parent.id == folder.id || isDescendant(parent, of: folder) { return false }
        folder.parent = parent
        save()
        return true
    }

    func isDescendant(_ candidate: Folder, of folder: Folder) -> Bool {
        var current = candidate.parent
        while let node = current {
            if node.id == folder.id { return true }
            current = node.parent
        }
        return false
    }

    /// Deletes a folder and its subfolders. Files go to the library root, or to the trash.
    func delete(_ folder: Folder, trashFiles: Bool) {
        let items = allItems(in: folder)
        if trashFiles {
            trash(items)
        } else {
            items.forEach { $0.folder = nil }
        }
        context.delete(folder)
        save()
    }

    /// Items of the folder and all subfolders (excluding trash).
    func allItems(in folder: Folder) -> [MediaItem] {
        var result = folder.items.filter { $0.trashedAt == nil }
        for child in folder.children {
            result += allItems(in: child)
        }
        return result
    }

    func stats(for folder: Folder) -> (count: Int, bytes: Int64) {
        validateCaches()
        if let cached = statsCache[folder.id] { return cached }
        let items = allItems(in: folder)
        let result = (count: items.count, bytes: items.reduce(Int64(0)) { $0 + $1.byteSize })
        statsCache[folder.id] = result
        return result
    }

    // MARK: - Categories

    @discardableResult
    func createCategory(name: String, symbol: String, colorHex: String) -> MediaCategory {
        let category = MediaCategory(name: name.trimmingCharacters(in: .whitespacesAndNewlines), symbol: symbol, colorHex: colorHex)
        context.insert(category)
        save()
        return category
    }

    func update(_ category: MediaCategory, name: String, symbol: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { category.name = trimmed }
        category.symbol = symbol
        category.colorHex = colorHex
        save()
    }

    func delete(_ category: MediaCategory) {
        context.delete(category)
        save()
    }
}
