import Foundation

/// Which slice of the library a collection screen shows.
enum MediaScope: Hashable {
    case library
    case folder(UUID)
    case category(UUID)
    case smart(SmartCollection)
    case trash
}

enum SmartCollection: String, CaseIterable, Identifiable {
    case favorites, recent, large, hidden
    var id: String { rawValue }

    var title: String {
        switch self {
        case .favorites: return L10n.Library.filterFavorites
        case .recent: return L10n.Library.filterRecent
        case .large: return L10n.Library.filterLarge
        case .hidden: return L10n.Library.filterHidden
        }
    }

    var symbol: String {
        switch self {
        case .favorites: return "heart.fill"
        case .recent: return "clock"
        case .large: return "arrow.up.left.and.arrow.down.right"
        case .hidden: return "eye.slash"
        }
    }
}

enum MediaFilter: String, CaseIterable, Identifiable {
    case all, photos, videos, gifs, favorites, duplicates, hidden, large
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L10n.Library.filterAll
        case .photos: return L10n.Library.filterPhotos
        case .videos: return L10n.Library.filterVideos
        case .gifs: return L10n.Library.filterGIF
        case .favorites: return L10n.Library.filterFavorites
        case .duplicates: return L10n.Duplicates.title
        case .hidden: return L10n.Library.filterHidden
        case .large: return L10n.Library.filterLarge
        }
    }
}

enum SortField: String, CaseIterable, Identifiable {
    case dateAdded, dateCreated, size, name, duration, type
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dateAdded: return L10n.Library.sortDateAdded
        case .dateCreated: return L10n.Library.sortDateCreated
        case .size: return L10n.Library.sortSize
        case .name: return L10n.Library.sortName
        case .duration: return L10n.Library.sortDuration
        case .type: return L10n.Library.sortType
        }
    }
}

struct MediaQuery {
    var scope: MediaScope
    var filter: MediaFilter = .all
    var sort: SortField = .dateAdded
    var ascending = false
    var search = ""
    /// Items in hidden or protected folders appear only inside their folder.
    var excludedFolderIDs: Set<UUID> = []
    /// Items of those folders, collected once from the folders (much cheaper than asking every item for its folder).
    var excludedItemIDs: Set<UUID>?
    /// The items given to `apply` are already the folder's own items (no per-item folder check needed).
    var prefilteredByFolder = false

    static func itemIDs(inFolders ids: Set<UUID>, _ folders: [Folder]) -> Set<UUID> {
        var result = Set<UUID>()
        for folder in folders where ids.contains(folder.id) {
            for item in folder.items { result.insert(item.id) }
        }
        return result
    }

    /// Hidden or protected folders and everything inside them.
    static func protectedFolderIDs(_ folders: [Folder]) -> Set<UUID> {
        var result = Set<UUID>()
        func include(_ folder: Folder) {
            guard result.insert(folder.id).inserted else { return }
            folder.children.forEach(include)
        }
        for folder in folders where folder.isHidden || folder.isLocked {
            include(folder)
        }
        return result
    }

    func apply(_ items: [MediaItem]) -> [MediaItem] {
        let now = Date()
        let recentLimit = now.addingTimeInterval(-MediaRepository.recentWindow)
        let showsHidden = filter == .hidden || scope == .smart(.hidden) || scope == .trash
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)

        let filtered = items.filter { item in
            // Scope
            switch scope {
            case .trash:
                if item.trashedAt == nil { return false }
            default:
                if item.trashedAt != nil { return false }
            }
            if !showsHidden && item.isHidden { return false }
            if let excludedItemIDs {
                if excludedItemIDs.contains(item.id) {
                    switch scope {
                    case .folder, .trash: break
                    default: return false
                    }
                }
            } else if !excludedFolderIDs.isEmpty, let folderID = item.folder?.id, excludedFolderIDs.contains(folderID) {
                switch scope {
                case .folder, .trash: break
                default: return false
                }
            }
            switch scope {
            case .library, .trash: break
            case .folder(let id): if !prefilteredByFolder && item.folder?.id != id { return false }
            case .category(let id): if !item.categories.contains(where: { $0.id == id }) { return false }
            case .smart(let smart):
                switch smart {
                case .favorites: if !item.isFavorite { return false }
                case .recent: if item.importedAt < recentLimit { return false }
                case .large: if item.byteSize < MediaRepository.largeFileThreshold { return false }
                case .hidden: if !item.isHidden { return false }
                }
            }
            // Filter chips
            switch filter {
            case .all: break
            case .photos: if item.kind != .photo { return false }
            case .videos: if item.kind != .video { return false }
            case .gifs: if item.kind != .gif { return false }
            case .favorites: if !item.isFavorite { return false }
            case .duplicates: break  // shown by DuplicatePairsSection, not as a filter
            case .hidden: if !item.isHidden { return false }
            case .large: if item.byteSize < MediaRepository.largeFileThreshold { return false }
            }
            // Search: name, folder, categories
            if !needle.isEmpty {
                let inName = item.name.localizedCaseInsensitiveContains(needle)
                let inFolder = item.folder?.name.localizedCaseInsensitiveContains(needle) ?? false
                let inCategory = item.categories.contains { $0.name.localizedCaseInsensitiveContains(needle) }
                if !(inName || inFolder || inCategory) { return false }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let ordered: Bool
            switch sort {
            case .dateAdded: ordered = lhs.importedAt < rhs.importedAt
            case .dateCreated: ordered = lhs.createdAt < rhs.createdAt
            case .size: ordered = lhs.byteSize < rhs.byteSize
            case .name: ordered = lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .duration: ordered = lhs.duration < rhs.duration
            case .type: ordered = (lhs.kindRaw, lhs.importedAt) < (rhs.kindRaw, rhs.importedAt)
            }
            return ascending ? ordered : !ordered
        }
    }
}
