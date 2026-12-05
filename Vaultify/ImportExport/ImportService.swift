import UIKit
import PhotosUI
import UniformTypeIdentifiers
import CryptoKit
import Observation

/// Imports copies of files into the vault. Originals in Files are never touched; originals in Photos are
/// removed only when the user turned that on, and only through iOS's own confirmation dialog.
@MainActor
@Observable
final class ImportService {
    struct Progress: Equatable {
        var total: Int
        var completed: Int
        var failed: Int
    }

    struct Summary {
        var imported = 0
        var failed = 0
    }

    private(set) var progress: Progress?

    private let repository: MediaRepository
    private let storage: StorageManager
    private let thumbnails: ThumbnailService
    private let toasts: ToastCenter
    /// Files opened via "Open in Vaultify" while the vault was locked.
    @ObservationIgnored private var pendingExternal: [URL] = []

    init(repository: MediaRepository, storage: StorageManager, thumbnails: ThumbnailService, toasts: ToastCenter) {
        self.repository = repository
        self.storage = storage
        self.thumbnails = thumbnails
        self.toasts = toasts
    }

    var isImporting: Bool { progress != nil }

    // MARK: - Entry points

    /// Photos picked in the system picker. When "Remove originals from Photos" is on, the originals of the
    /// files that were imported successfully are deleted afterwards — iOS always asks the user to confirm.
    func importPickerResults(_ results: [PHPickerResult], into folder: Folder?) async {
        guard !results.isEmpty else { return }
        let temporary = storage.url(for: .temporary)
        let imported = await run(count: results.count, folder: folder) { index in
            let provider = results[index].itemProvider
            let (url, name) = try await Self.copyRepresentation(of: provider, to: temporary)
            return (url, name, true)
        }
        guard deleteOriginalsFromPhotos else { return }
        let identifiers = imported.compactMap { results[$0.index].assetIdentifier }
        guard !identifiers.isEmpty else { return }
        switch await PhotoLibraryCleaner.delete(identifiers: identifiers) {
        case .deleted(let count, let requested):
            if count < requested {
                toasts.show(L10n.Import.originalsPartlyDeleted(count, requested), style: .info)
            } else {
                toasts.show(L10n.Import.originalsDeleted(count))
            }
        case .declined:
            toasts.show(L10n.Import.originalsKept, style: .info)
        case .noAccess:
            toasts.show(L10n.Import.originalsNoAccess, style: .error)
        case .failed:
            toasts.show(L10n.Import.originalsFailed, style: .error)
        }
    }

    /// Default on (the user asked for it); can be turned off in Settings.
    var deleteOriginalsFromPhotos: Bool = UserDefaults.standard.object(forKey: "vaultify.import.deleteOriginals") as? Bool ?? true {
        didSet { UserDefaults.standard.set(deleteOriginalsFromPhotos, forKey: "vaultify.import.deleteOriginals") }
    }

    /// URLs from the document picker (`asCopy: true`) or "Open in" are already private copies.
    @discardableResult
    func importFiles(_ urls: [URL], into folder: Folder?, deleteSourceAfter: Bool) async -> [MediaItem] {
        guard !urls.isEmpty else { return [] }
        return await run(count: urls.count, folder: folder) { index in
            let url = urls[index]
            return (url, url.lastPathComponent, deleteSourceAfter)
        }.map { $0.item }
    }

    /// "Open in Vaultify" with a `.vlt` file: handed to the backup restore flow.
    @ObservationIgnored var onBackupOpened: ((URL) -> Void)?

    /// Called from `.onOpenURL`. Imports now if unlocked, otherwise after the next unlock.
    func handleOpenedURL(_ url: URL) {
        if url.pathExtension.lowercased() == VLT.fileExtension {
            onBackupOpened?(url)
            return
        }
        pendingExternal.append(url)
        if repository.security.masterKey != nil {
            Task { await processPendingExternal() }
        }
    }

    func processPendingExternal() async {
        guard !pendingExternal.isEmpty, repository.security.masterKey != nil else { return }
        let urls = pendingExternal
        pendingExternal.removeAll()
        let local: [(url: URL, name: String)] = urls.compactMap { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let copy = storage.newTemporaryURL(extension: url.pathExtension.isEmpty ? "bin" : url.pathExtension)
            do {
                try FileManager.default.copyItem(at: url, to: copy)
                try? FileManager.default.removeItem(at: url) // iOS Inbox copy, not the user's original
                return (copy, url.lastPathComponent)
            } catch {
                return nil
            }
        }
        await run(count: local.count, folder: nil) { index in
            (local[index].url, local[index].name, true)
        }
    }

    // MARK: - Pipeline

    /// Imports one source after another. Returns the items that made it into the vault (with their source index).
    @discardableResult
    private func run(
        count: Int,
        folder: Folder?,
        source: @escaping (Int) async throws -> (url: URL, name: String, deleteAfter: Bool)
    ) async -> [(index: Int, item: MediaItem)] {
        guard count > 0 else { return [] }
        guard let key = repository.security.masterKey else {
            toasts.error(VaultError.vaultLocked)
            return []
        }
        var imported: [(index: Int, item: MediaItem)] = []
        progress = Progress(total: count, completed: 0, failed: 0)
        UIApplication.shared.isIdleTimerDisabled = true
        var summary = Summary()

        for index in 0..<count {
            do {
                let (url, name, deleteAfter) = try await source(index)
                defer { if deleteAfter { FileStore.removeIfExists(url) } }
                let item = try await importOne(url: url, name: name, folder: folder, key: key)
                imported.append((index, item))
                summary.imported += 1
            } catch {
                summary.failed += 1
                Log.storage.error("Import failed: \(error.localizedDescription, privacy: .public)")
            }
            progress?.completed = summary.imported
            progress?.failed = summary.failed
        }

        repository.save()
        UIApplication.shared.isIdleTimerDisabled = false
        progress = nil
        if summary.failed == 0 {
            toasts.show(L10n.Import.done(summary.imported))
        } else {
            toasts.show(L10n.Import.doneWithErrors(summary.imported, summary.failed), style: .error)
        }
        return imported
    }

    private struct Prepared: Sendable {
        let probe: MediaProbe
        let plaintextLength: UInt64
        let sha256: String
        let thumbnailPath: String?
    }

    @discardableResult
    private func importOne(url: URL, name: String, folder: Folder?, key: SymmetricKey) async throws -> MediaItem {
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        let kind = MediaKind.from(type: type)
        let id = UUID()
        let relativePath = storage.relativeMediaPath(id: id, directory: kind.directory)
        let destination = storage.absoluteURL(forRelativePath: relativePath)
        let thumbnails = self.thumbnails

        let available = DiskSpace.availableBytes() ?? .max
        let needed = FileStore.fileSize(url) * 2
        guard available > needed else { throw VaultError.insufficientSpace(needed: needed, available: available) }

        let prepared: Prepared
        do {
            prepared = try await Task.detached(priority: .userInitiated) {
                let probe = await MediaProber.probe(url: url, kind: kind)
                let result = try EncryptedFile.encrypt(source: url, destination: destination, masterKey: key)
                var thumbnailPath: String?
                if let jpeg = probe.thumbnailJPEG {
                    thumbnailPath = try? thumbnails.store(jpeg: jpeg, id: id, masterKey: key)
                }
                return Prepared(probe: probe, plaintextLength: result.plaintextLength,
                                sha256: result.sha256, thumbnailPath: thumbnailPath)
            }.value
        } catch {
            FileStore.removeIfExists(destination)
            throw error
        }

        let item = MediaItem(id: id, name: name, kind: kind, relativePath: relativePath)
        item.uti = type.identifier
        item.byteSize = Int64(prepared.plaintextLength)
        item.sha256 = prepared.sha256
        item.width = prepared.probe.width
        item.height = prepared.probe.height
        item.duration = prepared.probe.duration
        item.frameRate = prepared.probe.frameRate
        item.codec = prepared.probe.codec
        item.createdAt = prepared.probe.createdAt ?? Self.fileDate(url) ?? Date()
        item.thumbnailPath = prepared.thumbnailPath
        item.folder = folder
        repository.context.insert(item)
        return item
    }

    /// Imports one file without progress UI (downloads, captured frames). The source file is left in place.
    @discardableResult
    func importSingle(url: URL, name: String, folder: Folder?) async throws -> MediaItem {
        let key = try repository.requireKey()
        let item = try await importOne(url: url, name: name, folder: folder, key: key)
        repository.save()
        return item
    }

    private static func fileDate(_ url: URL) -> Date? {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate
    }

    /// Copies the picker's file representation into our temp folder (the system file is deleted after the callback).
    private static func copyRepresentation(of provider: NSItemProvider, to directory: URL) async throws -> (URL, String) {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        guard let type = types.first(where: { $0.conforms(to: .movie) })
                ?? types.first(where: { $0.conforms(to: .gif) })
                ?? types.first(where: { $0.conforms(to: .image) && $0 != .livePhoto })
                ?? types.first
        else { throw VaultError.unsupportedFormat }

        let url: URL = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { fileURL, error in
                guard let fileURL else {
                    continuation.resume(throwing: error ?? VaultError.unsupportedFormat)
                    return
                }
                let ext = fileURL.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "bin") : fileURL.pathExtension
                let copy = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                do {
                    try FileManager.default.copyItem(at: fileURL, to: copy)
                    continuation.resume(returning: copy)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        let base = provider.suggestedName ?? "Vaultify_\(Int(Date().timeIntervalSince1970))"
        let name = base.contains(".") ? base : "\(base).\(url.pathExtension)"
        return (url, name)
    }
}
