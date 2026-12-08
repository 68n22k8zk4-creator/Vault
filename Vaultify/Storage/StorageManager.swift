import Foundation

/// Directories inside `Application Support/Vaultify/`.
enum VaultDirectory: String, CaseIterable {
    case media = "Media"
    case photos = "Media/Photos"
    case videos = "Media/Videos"
    case documents = "Media/Documents"
    case thumbnails = "Thumbnails"
    case archives = "Archives"
    case database = "Database"
    case keys = "Keys"
    case backups = "Backups"
    /// Finished browser downloads waiting to be encrypted (imported on the next unlock).
    case downloads = "Downloads"
    case temporary = "Temporary"
}

/// Owns the on-disk layout of the vault. All paths stored in the database are relative to `root`.
final class StorageManager {
    private enum Keys {
        static let excludeFromDeviceBackup = "vaultify.excludeFromDeviceBackup"
    }

    let root: URL
    private let fileManager = FileManager.default

    init() throws {
        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            root = support.appendingPathComponent("Vaultify", isDirectory: true)
        } catch {
            throw VaultError.storageUnavailable(error.localizedDescription)
        }
    }

    /// Creates every directory with Data Protection and applies the device-backup preference.
    func prepare() throws {
        do {
            for directory in VaultDirectory.allCases {
                let url = self.url(for: directory)
                if !fileManager.fileExists(atPath: url.path) {
                    try fileManager.createDirectory(
                        at: url,
                        withIntermediateDirectories: true,
                        attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
                    )
                }
            }
            try applyDeviceBackupPreference()
            clearTemporary()
        } catch {
            throw VaultError.storageUnavailable(error.localizedDescription)
        }
    }

    // MARK: - Paths

    func url(for directory: VaultDirectory) -> URL {
        root.appendingPathComponent(directory.rawValue, isDirectory: true)
    }

    /// Path of a stored item, sharded by the first two UUID characters: `Media/Videos/ab/ab12…-uuid.vef`.
    func relativeMediaPath(id: UUID, directory: VaultDirectory) -> String {
        let name = id.uuidString.lowercased()
        return "\(directory.rawValue)/\(name.prefix(2))/\(name).vef"
    }

    func absoluteURL(forRelativePath path: String) -> URL {
        root.appendingPathComponent(path, isDirectory: false)
    }

    func relativePath(of url: URL) -> String? {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }

    func newTemporaryURL(extension ext: String = "tmp") -> URL {
        url(for: .temporary).appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    // MARK: - Device backup (iCloud / computer)

    /// Default: the vault is excluded — `.vlt` is the real backup, and iCloud should not hold a duplicate.
    var excludeFromDeviceBackup: Bool {
        get { UserDefaults.standard.object(forKey: Keys.excludeFromDeviceBackup) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.excludeFromDeviceBackup)
            try? applyDeviceBackupPreference()
        }
    }

    private func applyDeviceBackupPreference() throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = excludeFromDeviceBackup
        var rootURL = root
        try rootURL.setResourceValues(values)
    }

    // MARK: - Maintenance

    func clearTemporary() {
        let temporary = url(for: .temporary)
        guard let items = try? fileManager.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fileManager.removeItem(at: item)
        }
    }

    /// Removes plaintext copies made for sharing/exporting (folders `export-*`, archives `*.zip`).
    func clearTemporaryExports() {
        let temporary = url(for: .temporary)
        guard let items = try? fileManager.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil) else { return }
        for item in items where item.lastPathComponent.hasPrefix("export-") || item.pathExtension.lowercased() == "zip" {
            try? fileManager.removeItem(at: item)
        }
    }

    /// Total bytes used by a directory (recursive).
    /// Backups written inside the app for "Save to Files"; removed once handed over.
    func clearOutgoingBackups() {
        try? fileManager.removeItem(at: url(for: .backups).appendingPathComponent("Outgoing", isDirectory: true))
    }

    /// Leftovers of interrupted restores (staging folders) and unsent outgoing backups.
    /// `old-*` folders are handled by `BackupRestorer.recoverInterruptedSwap`, never deleted blindly.
    func clearBackupLeftovers() {
        let base = url(for: .backups)
        guard let items = try? fileManager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return }
        for item in items where item.lastPathComponent.hasPrefix("restore-") || item.lastPathComponent == "Outgoing" {
            try? fileManager.removeItem(at: item)
        }
    }

    func size(of directory: VaultDirectory) -> Int64 {
        let base = url(for: directory)
        guard let enumerator = fileManager.enumerator(
            at: base, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true {
                total += Int64(values?.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}
