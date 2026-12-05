import Foundation
import Photos
import CryptoKit

/// Decrypts copies of vault files for sharing, saving to Photos/Files and ZIP archives.
/// Plaintext copies live only in `Temporary/` and are removed after use (and on every launch).
@MainActor
final class ExportService {
    private let repository: MediaRepository
    private let storage: StorageManager

    init(repository: MediaRepository, storage: StorageManager) {
        self.repository = repository
        self.storage = storage
    }

    /// Decrypts items into a fresh temp folder using their original names (made unique).
    func decryptToTemporary(_ items: [MediaItem]) async throws -> [URL] {
        let key = try repository.requireKey()
        let folder = storage.url(for: .temporary).appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var usedNames = Set<String>()
        var jobs: [(source: URL, destination: URL)] = []
        for item in items {
            let name = Self.uniqueName(item.name, used: &usedNames)
            jobs.append((repository.fileURL(for: item), folder.appendingPathComponent(name)))
        }
        return try await Task.detached(priority: .userInitiated) {
            var results: [URL] = []
            for job in jobs {
                let reader = try EncryptedFileReader(url: job.source, masterKey: key)
                try reader.decrypt(to: job.destination)
                results.append(job.destination)
            }
            return results
        }.value
    }

    /// Saves photos and videos to the iPhone library (add-only permission). Returns how many were saved.
    func saveToPhotos(_ items: [MediaItem]) async throws -> Int {
        let media = items.filter { $0.kind != .document }
        guard !media.isEmpty else { return 0 }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photosDenied }
        let urls = try await decryptToTemporary(media)
        defer { cleanup(urls) }
        let kinds = media.map(\.kind)
        try await PHPhotoLibrary.shared().performChanges {
            for (url, kind) in zip(urls, kinds) {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: kind == .video ? .video : .photo, fileURL: url, options: nil)
            }
        }
        return media.count
    }

    /// Builds `Vaultify-<date>.zip` in the temp folder. The caller shares/saves it, then calls `cleanup`.
    func makeZip(_ items: [MediaItem]) async throws -> URL {
        let urls = try await decryptToTemporary(items)
        guard let folder = urls.first?.deletingLastPathComponent() else { throw VaultError.fileCorrupted }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let named = folder.deletingLastPathComponent().appendingPathComponent("Vaultify-\(formatter.string(from: Date()))", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: named)
        let zipURL = named.appendingPathExtension("zip")
        try await Task.detached(priority: .userInitiated) {
            try Self.zipDirectory(named, to: zipURL)
            try? FileManager.default.removeItem(at: named)
        }.value
        return zipURL
    }

    func cleanup(_ urls: [URL]) {
        let folders = Set(urls.map { $0.deletingLastPathComponent() })
        for url in urls { FileStore.removeIfExists(url) }
        for folder in folders where folder.lastPathComponent.hasPrefix("export-") {
            FileStore.removeIfExists(folder)
        }
    }

    enum ExportError: LocalizedError {
        case photosDenied
        var errorDescription: String? { L10n.Export.photosDenied }
    }

    // MARK: - Helpers

    /// Uses the system's built-in ZIP writer (NSFileCoordinator `.forUploading`), no third-party code.
    nonisolated static func zipDirectory(_ directory: URL, to destination: URL) throws {
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: directory, options: [.forUploading], error: &coordinatorError) { zipped in
            do {
                FileStore.removeIfExists(destination)
                try FileManager.default.copyItem(at: zipped, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinatorError ?? copyError { throw error }
    }

    private static func uniqueName(_ name: String, used: inout Set<String>) -> String {
        let clean = name.replacingOccurrences(of: "/", with: "_")
        var candidate = clean.isEmpty ? "file" : clean
        let base = (candidate as NSString).deletingPathExtension
        let ext = (candidate as NSString).pathExtension
        var counter = 2
        while used.contains(candidate.lowercased()) {
            candidate = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            counter += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }
}
