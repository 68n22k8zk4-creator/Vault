import Foundation
import Photos
import SwiftData
import Observation
import UIKit

/// Imports the whole Photos library or the Hidden album through PhotoKit (with the user's "Full Access"),
/// optionally auto-sorting into folders. Files go: Photos → temporary file → (classify) → encrypted vault → temp deleted.
/// Already imported assets are remembered, so an interrupted import continues where it stopped.
@MainActor
@Observable
final class PhotoLibraryImporter {
    enum Source { case library, hidden }

    struct Options {
        var includeVideos = true
        var includeHidden = false
        var skipImported = true
        var autoSort = false
        var sensitivity: AdultSensitivity = .normal
        var deleteOriginals = false
        var hideInVault = false
    }

    struct Counts {
        var photos = 0
        var videos = 0
        var alreadyImported = 0
    }

    struct Summary {
        var imported = 0
        var failed = 0
        var skipped = 0
        var sorted: [SortCategory: Int] = [:]
        var originalsDeleted = 0
        var stopReason: String?
    }

    enum Phase {
        case idle
        case running
        case finished(Summary)
    }

    private let storage: StorageManager
    private let repository: MediaRepository
    private let importer: ImportService
    private let toasts: ToastCenter

    private(set) var phase: Phase = .idle
    private(set) var done = 0
    private(set) var total = 0
    private(set) var currentName = ""
    @ObservationIgnored private var cancelled = false
    @ObservationIgnored private var importedIDs: Set<String>?

    init(storage: StorageManager, repository: MediaRepository, importer: ImportService, toasts: ToastCenter) {
        self.storage = storage
        self.repository = repository
        self.importer = importer
        self.toasts = toasts
    }

    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    // MARK: - Access

    var authorization: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }

    func requestAccess() async -> PHAuthorizationStatus {
        let status = authorization
        guard status == .notDetermined else { return status }
        return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: - Fetching

    /// Assets of the source, oldest first (so the vault keeps the library's order).
    func assets(source: Source, includeVideos: Bool, includeHidden: Bool) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.includeHiddenAssets = source == .hidden || includeHidden
        options.predicate = includeVideos
            ? NSPredicate(format: "mediaType == %ld OR mediaType == %ld", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
            : NSPredicate(format: "mediaType == %ld", PHAssetMediaType.image.rawValue)
        let result: PHFetchResult<PHAsset>
        switch source {
        case .library:
            result = PHAsset.fetchAssets(with: options)
        case .hidden:
            guard let album = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumAllHidden, options: nil).firstObject
            else { return [] }
            result = PHAsset.fetchAssets(in: album, options: options)
        }
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    func counts(of assets: [PHAsset]) -> Counts {
        let imported = loadImportedIDs()
        var counts = Counts()
        for asset in assets {
            if asset.mediaType == .video { counts.videos += 1 } else { counts.photos += 1 }
            if imported.contains(asset.localIdentifier) { counts.alreadyImported += 1 }
        }
        return counts
    }

    func isImported(_ asset: PHAsset) -> Bool {
        loadImportedIDs().contains(asset.localIdentifier)
    }

    // MARK: - Run

    func cancel() { cancelled = true }

    func reset() {
        if !isRunning { phase = .idle }
    }

    func run(_ assets: [PHAsset], options: Options, into target: Folder? = nil) async {
        guard !isRunning else { return }
        var imported = loadImportedIDs()
        let queue = options.skipImported ? assets.filter { !imported.contains($0.localIdentifier) } : assets
        var summary = Summary(skipped: assets.count - queue.count)
        guard !queue.isEmpty else {
            phase = .finished(summary)
            return
        }

        cancelled = false
        phase = .running
        done = 0
        total = queue.count
        let activity = beginActivity()
        defer { endActivity(activity) }

        let selfies = options.autoSort ? selfieIDs() : []
        let sorter = options.autoSort ? AutoSorter(sensitivity: options.sensitivity) : nil
        let temporary = storage.url(for: .temporary)
        var deletable: [String] = []

        assetLoop: for asset in queue {
            if cancelled {
                summary.stopReason = L10n.LibraryImport.stoppedByUser
                break assetLoop
            }
            currentName = asset.creationDate.map { Formatters.date($0, locale: .current) } ?? ""
            do {
                let file = try await Self.export(asset, to: temporary)
                defer { FileStore.removeIfExists(file) }

                var category: SortCategory?
                if let sorter {
                    let hints = AssetHints(
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        isSelfie: selfies.contains(asset.localIdentifier)
                    )
                    let isVideo = asset.mediaType == .video
                    category = await Task.detached(priority: .utility) {
                        sorter.classify(fileURL: file, isVideo: isVideo, hints: hints)
                    }.value
                }
                let folder = category.map { self.folder(for: $0, isVideo: asset.mediaType == .video) } ?? target
                let item = try await importer.importSingle(url: file, name: Self.displayName(asset, file: file), folder: folder)
                if let created = asset.creationDate { item.createdAt = created }
                item.isFavorite = asset.isFavorite
                if options.hideInVault { item.isHidden = true }

                imported.insert(asset.localIdentifier)
                deletable.append(asset.localIdentifier)
                summary.imported += 1
                if let category { summary.sorted[category, default: 0] += 1 }
                if summary.imported % 25 == 0 {
                    repository.save()
                    saveImportedIDs(imported)
                }
            } catch let error as VaultError {
                summary.failed += 1
                switch error {
                case .insufficientSpace, .vaultLocked:
                    summary.stopReason = error.localizedDescription
                    break assetLoop
                default:
                    break
                }
            } catch {
                summary.failed += 1
                Log.storage.error("Library import failed for one asset: \(error.localizedDescription, privacy: .public)")
            }
            done += 1
        }

        repository.save()
        saveImportedIDs(imported)
        currentName = ""

        if options.deleteOriginals, !deletable.isEmpty {
            if case .deleted(let count, _) = await PhotoLibraryCleaner.delete(identifiers: deletable) {
                summary.originalsDeleted = count
                // Deleted assets are gone from Photos; forgetting them keeps the list small.
                saveImportedIDs(imported.subtracting(deletable))
            }
        }
        phase = .finished(summary)
    }

    // MARK: - Export

    /// Writes the asset's current version (edited if edited) to a temporary file. iCloud originals are downloaded
    /// by iOS from your iCloud Photos — Vaultify uses no server of its own.
    nonisolated static func export(_ asset: PHAsset, to directory: URL) async throws -> URL {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferred: [PHAssetResourceType] = asset.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        guard let resource = preferred.lazy.compactMap({ type in resources.first { $0.type == type } }).first
                ?? resources.first else { throw VaultError.unsupportedFormat }
        let ext = (resource.originalFilename as NSString).pathExtension
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext.isEmpty ? "jpg" : ext.lowercased())
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        return url
    }

    private static func displayName(_ asset: PHAsset, file: URL) -> String {
        let original = PHAssetResource.assetResources(for: asset)
            .first { $0.type == .photo || $0.type == .video }?.originalFilename
        guard let original else { return file.lastPathComponent }
        // Keep the original name but the extension of what was exported (edited photos are often JPEG/HEIC).
        return (original as NSString).deletingPathExtension + "." + file.pathExtension
    }

    private func selfieIDs() -> Set<String> {
        guard let album = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumSelfPortraits, options: nil).firstObject
        else { return [] }
        var ids = Set<String>()
        PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    // MARK: - Folders

    /// "Photos/<category>", "Videos/<category>", "18+/Photos|Videos". Created on first use; the 18+ folder is hidden.
    /// Folders the user renamed keep working (remembered by id); deleted ones are created again.
    private func folder(for category: SortCategory, isVideo: Bool) -> Folder {
        let kindKey = isVideo ? "video" : "photo"
        if category == .adult {
            let root = folder(key: "adult", name: L10n.AutoSort.adult, color: category.colorHex, parent: nil)
            if !root.isHidden { repository.setFolderFlags(root, hidden: true, locked: root.isLocked) }
            return folder(key: "adult.\(kindKey)", name: isVideo ? L10n.AutoSort.videos : L10n.AutoSort.photos,
                          color: category.colorHex, parent: root)
        }
        let root = folder(key: kindKey, name: isVideo ? L10n.AutoSort.videos : L10n.AutoSort.photos,
                          color: isVideo ? "#3E63DD" : "#8B5CF6", parent: nil)
        return folder(key: "\(kindKey).\(category.rawValue)", name: category.title, color: category.colorHex, parent: root)
    }

    @ObservationIgnored private var folderCache: [String: Folder] = [:]

    private func folder(key: String, name: String, color: String, parent: Folder?) -> Folder {
        if let cached = folderCache[key], cached.modelContext != nil { return cached }
        var map = UserDefaults.standard.dictionary(forKey: "vaultify.autosort.folders") as? [String: String] ?? [:]
        if let idString = map[key], let id = UUID(uuidString: idString) {
            let descriptor = FetchDescriptor<Folder>(predicate: #Predicate { $0.id == id })
            if let existing = try? repository.context.fetch(descriptor).first {
                folderCache[key] = existing
                return existing
            }
        }
        let created = repository.createFolder(name: name, colorHex: color, parent: parent)
        map[key] = created.id.uuidString
        UserDefaults.standard.set(map, forKey: "vaultify.autosort.folders")
        folderCache[key] = created
        return created
    }

    // MARK: - Imported list

    private var importedListURL: URL {
        storage.url(for: .database).appendingPathComponent("photos-imported.json")
    }

    private func loadImportedIDs() -> Set<String> {
        if let importedIDs { return importedIDs }
        let ids = (try? Data(contentsOf: importedListURL)).flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
        importedIDs = ids
        return ids
    }

    private func saveImportedIDs(_ ids: Set<String>) {
        importedIDs = ids
        if let data = try? JSONEncoder().encode(ids) {
            try? data.write(to: importedListURL, options: .atomic)
        }
    }

    // MARK: - Activity

    private func beginActivity() -> UIBackgroundTaskIdentifier {
        UIApplication.shared.isIdleTimerDisabled = true
        return UIApplication.shared.beginBackgroundTask(withName: "vaultify.library-import") { [weak self] in
            self?.cancelled = true
        }
    }

    private func endActivity(_ identifier: UIBackgroundTaskIdentifier) {
        UIApplication.shared.isIdleTimerDisabled = false
        if identifier != .invalid { UIApplication.shared.endBackgroundTask(identifier) }
    }
}
