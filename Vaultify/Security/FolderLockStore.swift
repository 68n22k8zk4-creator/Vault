import Foundation
import CryptoKit

/// Optional own PIN per protected folder, stored as a salted PBKDF2 hash in `Keys/folder-locks.json`.
/// It controls access in the app; files stay encrypted with the vault key like all others.
final class FolderLockStore {
    private struct Entry: Codable {
        var salt: Data
        var hash: Data
        var iterations: UInt32
        var length: Int
    }

    private let url: URL
    private var entries: [UUID: Entry] = [:]
    private static let iterations: UInt32 = 200_000

    init(storage: StorageManager) {
        url = storage.url(for: .keys).appendingPathComponent("folder-locks.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([UUID: Entry].self, from: data) {
            entries = decoded
        }
    }

    func hasPIN(for folderID: UUID) -> Bool {
        entries[folderID] != nil
    }

    func pinLength(for folderID: UUID) -> Int {
        entries[folderID]?.length ?? 4
    }

    func setPIN(_ pin: String, for folderID: UUID) throws {
        let salt = PBKDF2.randomBytes(16)
        let hash = try PBKDF2.deriveKey(password: pin, salt: salt, iterations: Self.iterations)
        entries[folderID] = Entry(salt: salt, hash: hash, iterations: Self.iterations, length: pin.count)
        try persist()
    }

    func removePIN(for folderID: UUID) {
        entries[folderID] = nil
        try? persist()
    }

    func verify(_ pin: String, for folderID: UUID) async -> Bool {
        guard let entry = entries[folderID] else { return false }
        return await Task.detached(priority: .userInitiated) {
            guard let candidate = try? PBKDF2.deriveKey(password: pin, salt: entry.salt, iterations: entry.iterations) else {
                return false
            }
            // Constant-time comparison.
            return candidate.count == entry.hash.count
                && zip(candidate, entry.hash).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
        }.value
    }

    // MARK: - Backup

    /// Raw entries (salted hashes only) for `.vlt` backups.
    func exportData() -> Data? {
        entries.isEmpty ? nil : try? JSONEncoder().encode(entries)
    }

    /// Replace: entries become exactly the backup's. Merge: only folders without a PIN get one.
    func restore(from data: Data?, replace: Bool) {
        let incoming = data.flatMap { try? JSONDecoder().decode([UUID: Entry].self, from: $0) } ?? [:]
        if replace {
            entries = incoming
        } else {
            for (id, entry) in incoming where entries[id] == nil {
                entries[id] = entry
            }
        }
        try? persist()
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(entries)
        try FileStore.writeAtomically(data, to: url)
    }
}
