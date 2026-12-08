import Foundation
import SwiftData
import CryptoKit

struct StorageReport {
    var photos: Int64 = 0
    var videos: Int64 = 0
    var documents: Int64 = 0
    var thumbnails: Int64 = 0
    var database: Int64 = 0
    var other: Int64 = 0
    var free: Int64?

    var photoCount = 0
    var videoCount = 0
    var gifCount = 0
    var documentCount = 0
    var favoriteCount = 0
    var hiddenCount = 0
    var trashCount = 0
    var trashBytes: Int64 = 0
    var folderCount = 0
    var categoryCount = 0
    var playlistCount = 0

    var vaultTotal: Int64 { photos + videos + documents + thumbnails + database + other }
}

struct IntegrityReport {
    /// Encrypted files no record points to (left by an interrupted delete or import).
    var orphanFiles: [URL] = []
    var orphanBytes: Int64 = 0
    /// Records whose encrypted file is gone.
    var missingItemIDs: [UUID] = []

    var isClean: Bool { orphanFiles.isEmpty && missingItemIDs.isEmpty }
}

/// Storage overview and repair tools. Nothing is deleted without the user confirming in the UI.
@MainActor
final class VaultMaintenance {
    private let storage: StorageManager
    private let repository: MediaRepository
    private let thumbnails: ThumbnailService
    private let security: SecurityManager

    init(storage: StorageManager, repository: MediaRepository, thumbnails: ThumbnailService, security: SecurityManager) {
        self.storage = storage
        self.repository = repository
        self.thumbnails = thumbnails
        self.security = security
    }

    // MARK: - Report

    func report() async -> StorageReport {
        var report = StorageReport()
        let context = repository.context
        let items = (try? context.fetch(FetchDescriptor<MediaItem>())) ?? []
        for item in items {
            if item.trashedAt != nil {
                report.trashCount += 1
                report.trashBytes += item.byteSize
                continue
            }
            switch item.kind {
            case .photo: report.photoCount += 1
            case .gif: report.gifCount += 1
            case .video: report.videoCount += 1
            case .document: report.documentCount += 1
            }
            if item.isFavorite { report.favoriteCount += 1 }
            if item.isHidden { report.hiddenCount += 1 }
        }
        report.folderCount = (try? context.fetchCount(FetchDescriptor<Folder>())) ?? 0
        report.categoryCount = (try? context.fetchCount(FetchDescriptor<MediaCategory>())) ?? 0
        report.playlistCount = (try? context.fetchCount(FetchDescriptor<Playlist>())) ?? 0

        let storage = self.storage
        let sizes = await Task.detached(priority: .utility) { () -> [VaultDirectory: Int64] in
            var result: [VaultDirectory: Int64] = [:]
            for directory in [VaultDirectory.photos, .videos, .documents, .thumbnails, .database,
                              .archives, .temporary, .downloads, .backups] {
                result[directory] = storage.size(of: directory)
            }
            return result
        }.value
        report.photos = sizes[.photos] ?? 0
        report.videos = sizes[.videos] ?? 0
        report.documents = sizes[.documents] ?? 0
        report.thumbnails = sizes[.thumbnails] ?? 0
        report.database = sizes[.database] ?? 0
        report.other = (sizes[.archives] ?? 0) + (sizes[.temporary] ?? 0) + (sizes[.downloads] ?? 0) + (sizes[.backups] ?? 0)
        report.free = DiskSpace.availableBytes()
        return report
    }

    // MARK: - Temporary files

    /// Decrypted exports, unfinished imports and restore leftovers. Never vault files.
    func clearTemporary() {
        storage.clearTemporary()
        storage.clearBackupLeftovers()
    }

    // MARK: - Thumbnails

    var itemsMissingThumbnails: [MediaItem] {
        let items = (try? repository.context.fetch(FetchDescriptor<MediaItem>())) ?? []
        return items.filter { item in
            guard item.kind != .document else { return false }
            guard let path = item.thumbnailPath else { return true }
            return !FileManager.default.fileExists(atPath: storage.absoluteURL(forRelativePath: path).path)
        }
    }

    /// Decrypts each file to a temporary copy, makes a new thumbnail and deletes the copy.
    func regenerateThumbnails(progress: (Int, Int) -> Void) async -> Int {
        guard let key = security.masterKey else { return 0 }
        let items = itemsMissingThumbnails
        var fixed = 0
        for (index, item) in items.enumerated() {
            progress(index, items.count)
            let source = storage.absoluteURL(forRelativePath: item.relativePath)
            let temp = storage.newTemporaryURL(extension: item.kind == .video ? "mov" : "img")
            let id = item.id
            let kind = item.kind
            let thumbnails = self.thumbnails
            let path: String? = await Task.detached(priority: .utility) {
                defer { FileStore.removeIfExists(temp) }
                guard let reader = try? EncryptedFileReader(url: source, masterKey: key),
                      (try? reader.decrypt(to: temp)) != nil else { return nil }
                let probe = await MediaProber.probe(url: temp, kind: kind)
                guard let jpeg = probe.thumbnailJPEG else { return nil }
                return try? thumbnails.store(jpeg: jpeg, id: id, masterKey: key)
            }.value
            if let path {
                item.thumbnailPath = path
                fixed += 1
            }
        }
        progress(items.count, items.count)
        repository.save()
        thumbnails.purgeCache()
        return fixed
    }

    // MARK: - Integrity

    func integrityScan() async -> IntegrityReport {
        let items = (try? repository.context.fetch(FetchDescriptor<MediaItem>())) ?? []
        var known = Set<String>()
        var paths: [(UUID, String)] = []
        for item in items {
            known.insert(item.relativePath)
            if let thumb = item.thumbnailPath { known.insert(thumb) }
            paths.append((item.id, item.relativePath))
        }
        let storage = self.storage
        return await Task.detached(priority: .utility) { () -> IntegrityReport in
            var report = IntegrityReport()
            let fm = FileManager.default
            let recent = Date().addingTimeInterval(-15 * 60)
            for directory in [VaultDirectory.media, .thumbnails] {
                let base = storage.url(for: directory)
                guard let subpaths = try? fm.subpathsOfDirectory(atPath: base.path) else { continue }
                for subpath in subpaths {
                    let relative = directory.rawValue + "/" + subpath
                    guard !known.contains(relative) else { continue }
                    let url = base.appendingPathComponent(subpath)
                    guard let attributes = try? fm.attributesOfItem(atPath: url.path),
                          attributes[.type] as? FileAttributeType == .typeRegular else { continue }
                    // Files touched in the last minutes may belong to an import still running.
                    if let modified = attributes[.modificationDate] as? Date, modified > recent { continue }
                    report.orphanFiles.append(url)
                    report.orphanBytes += (attributes[.size] as? NSNumber)?.int64Value ?? 0
                }
            }
            for (id, path) in paths where !fm.fileExists(atPath: storage.absoluteURL(forRelativePath: path).path) {
                report.missingItemIDs.append(id)
            }
            return report
        }.value
    }

    /// Only files no record points to; confirmed by the user first.
    func removeOrphans(_ report: IntegrityReport) {
        report.orphanFiles.forEach(FileStore.removeIfExists)
    }

    /// Records without a file go to the trash (still reversible) rather than being erased.
    func trashMissing(_ report: IntegrityReport) {
        let ids = Set(report.missingItemIDs)
        let items = ((try? repository.context.fetch(FetchDescriptor<MediaItem>())) ?? []).filter { ids.contains($0.id) }
        repository.trash(items)
    }
}
