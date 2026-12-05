import Foundation

/// Atomic file operations. A file is never half-written at its final path.
enum FileStore {
    private static var fileManager: FileManager { .default }

    /// Writes data to a sibling temp file, then atomically renames it into place.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        try ensureParentExists(of: url)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Moves a finished file into its final location, replacing an existing one atomically.
    static func moveIntoPlace(from source: URL, to destination: URL) throws {
        try ensureParentExists(of: destination)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: source)
        } else {
            try fileManager.moveItem(at: source, to: destination)
        }
    }

    static func removeIfExists(_ url: URL) {
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }

    static func fileSize(_ url: URL) -> Int64 {
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func ensureParentExists(of url: URL) throws {
        let parent = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(
                at: parent,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
        }
    }
}
