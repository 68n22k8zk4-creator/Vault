import UIKit
import CryptoKit

/// Encrypted thumbnails on disk + a decoded in-memory cache.
final class ThumbnailService {
    private let storage: StorageManager
    private let cache = NSCache<NSString, UIImage>()

    init(storage: StorageManager) {
        self.storage = storage
        cache.countLimit = 800
    }

    func relativePath(for id: UUID) -> String {
        let name = id.uuidString.lowercased()
        return "\(VaultDirectory.thumbnails.rawValue)/\(name.prefix(2))/\(name).vef"
    }

    /// Encrypts and stores a JPEG thumbnail; returns its relative path.
    func store(jpeg: Data, id: UUID, masterKey: SymmetricKey) throws -> String {
        let path = relativePath(for: id)
        try EncryptedFile.encrypt(data: jpeg, destination: storage.absoluteURL(forRelativePath: path), masterKey: masterKey)
        return path
    }

    func cachedImage(path: String) -> UIImage? {
        cache.object(forKey: path as NSString)
    }

    func image(path: String, masterKey: SymmetricKey) async -> UIImage? {
        if let cached = cachedImage(path: path) { return cached }
        let url = storage.absoluteURL(forRelativePath: path)
        let data = await Task.detached(priority: .utility) { () -> Data? in
            guard let reader = try? EncryptedFileReader(url: url, masterKey: masterKey) else { return nil }
            return try? reader.readAll()
        }.value
        guard let data, let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        cache.setObject(image, forKey: path as NSString)
        return image
    }

    func remove(path: String?) {
        guard let path else { return }
        cache.removeObject(forKey: path as NSString)
        FileStore.removeIfExists(storage.absoluteURL(forRelativePath: path))
    }

    func purgeCache() {
        cache.removeAllObjects()
    }
}
