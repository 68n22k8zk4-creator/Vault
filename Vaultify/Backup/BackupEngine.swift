import Foundation
import CryptoKit

/// Thread-safe cancel flag shared between the UI and a running backup job.
final class BackupCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return flag
    }

    func cancel() {
        lock.lock(); flag = true; lock.unlock()
    }

    func check() throws {
        if isCancelled { throw VLT.Failure.cancelled }
    }
}

/// An encrypted vault file to put into the backup, under its relative path.
struct BackupSource {
    let relativePath: String
    let url: URL
}

/// Receives one file's plaintext during verify / restore.
protocol BackupFileSink: AnyObject {
    func append(_ data: Data) throws
    /// Returns the SHA-256 of everything appended.
    func finish() throws -> String
    func abort()
}

private final class HashSink: BackupFileSink {
    private var hasher = SHA256()
    func append(_ data: Data) throws { hasher.update(data: data) }
    func finish() throws -> String { hasher.finalize().map { String(format: "%02x", $0) }.joined() }
    func abort() {}
}

extension EncryptedFileStreamWriter: BackupFileSink {}

/// The blocking work of creating, checking and unpacking `.vlt` backups. Runs off the main thread.
///
/// Stream records:
/// summary  = 0x03 | length u64 | JSON
/// file     = 0x01 | pathLength u16 | path | size u64 | bytes
/// manifest = 0x02 | length u64 | JSON
/// end      = 0xFF
enum BackupEngine {
    typealias Progress = @Sendable (_ done: Int64, _ total: Int64) -> Void

    static let readBlock = 1 << 20

    struct ExportResult {
        let urls: [URL]
        let backupID: UUID
        let byteSize: Int64
        let fileCount: Int
        let itemCount: Int
        let partCount: Int
    }

    struct ReadResult {
        let summary: BackupSummary
        let manifest: BackupManifest
    }

    // MARK: - Export

    static func export(
        sources: [BackupSource],
        summary baseSummary: BackupSummary,
        manifest baseManifest: BackupManifest,
        keyData: Data,
        directory: URL,
        baseName: String,
        password: String,
        partSize: Int64?,
        cancel: BackupCancellation,
        handOff: ((URL, Int) throws -> Void)? = nil,
        progress: Progress
    ) throws -> ExportResult {
        let masterKey = SymmetricKey(data: keyData)

        // Open every source first: a missing or unreadable media file drops its item instead of
        // producing a backup that restores to a broken entry.
        var readers: [(BackupSource, EncryptedFileReader)] = []
        var missingMedia = Set<String>()
        for source in sources {
            if let reader = try? EncryptedFileReader(url: source.url, masterKey: masterKey) {
                readers.append((source, reader))
            } else if source.relativePath.hasPrefix(VaultDirectory.media.rawValue + "/") {
                missingMedia.insert(source.relativePath)
            }
        }
        var manifest = baseManifest
        if !missingMedia.isEmpty {
            Log.storage.error("Backup: \(missingMedia.count) media files unreadable, skipped")
            manifest.items.removeAll { missingMedia.contains($0.relativePath) }
        }
        let total = readers.reduce(Int64(0)) { $0 + Int64($1.1.plaintextLength) }

        let writer = try VLTWriter(directory: directory, baseName: baseName, password: password, partSize: partSize)
        writer.handOff = handOff
        var summary = baseSummary
        summary.backupID = writer.backupID
        summary.fileCount = readers.count
        summary.plainBytes = total
        summary.itemCount = manifest.items.count

        do {
            try writeJSONRecord(.summary, summary, to: writer)
            var done: Int64 = 0
            for (source, reader) in readers {
                try cancel.check()
                let pathData = Data(source.relativePath.utf8)
                var head = Data([VLT.RecordType.file.rawValue])
                head.append(UInt16(pathData.count).bigEndianData)
                head.append(pathData)
                head.append(reader.plaintextLength.bigEndianData)
                try writer.write(head)

                var hasher = SHA256()
                for index in 0..<reader.header.chunkCount {
                    try cancel.check()
                    try autoreleasepool {
                        let block = try reader.chunk(at: index)
                        hasher.update(data: block)
                        try writer.write(block)
                        done += Int64(block.count)
                    }
                    progress(done, total)
                }
                let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
                manifest.entries.append(.init(path: source.relativePath, size: reader.plaintextLength, sha256: digest))
            }
            try writeJSONRecord(.manifest, manifest, to: writer)
            try writer.write(Data([VLT.RecordType.end.rawValue]))
            let urls = try writer.finish()
            return ExportResult(
                urls: urls, backupID: writer.backupID, byteSize: writer.totalBytes,
                fileCount: readers.count, itemCount: manifest.items.count, partCount: writer.partCount
            )
        } catch {
            writer.abort()
            throw error
        }
    }

    private static func writeJSONRecord<T: Encodable>(_ type: VLT.RecordType, _ value: T, to writer: VLTWriter) throws {
        let json = try BackupJSON.encoder().encode(value)
        var record = Data([type.rawValue])
        record.append(UInt64(json.count).bigEndianData)
        record.append(json)
        try writer.write(record)
    }

    // MARK: - Read

    /// Only the header + summary: fast, used to show what a backup contains.
    static func peek(urls: [URL], password: String) throws -> BackupSummary {
        let reader = try VLTReader(urls: urls, password: password)
        return try readSummary(reader)
    }

    /// Checks every chunk and every file checksum without writing anything.
    static func verify(urls: [URL], password: String, cancel: BackupCancellation, progress: Progress) throws -> ReadResult {
        try read(urls: urls, password: password, cancel: cancel, progress: progress) { _, _ in HashSink() }
    }

    /// Unpacks every file, re-encrypted with the current vault key, into `staging` (mirroring the vault layout).
    static func unpack(
        urls: [URL], password: String, keyData: Data, staging: URL,
        cancel: BackupCancellation, progress: Progress
    ) throws -> ReadResult {
        let masterKey = SymmetricKey(data: keyData)
        return try read(urls: urls, password: password, cancel: cancel, progress: progress) { path, size in
            try EncryptedFileStreamWriter(
                destination: staging.appendingPathComponent(path),
                plaintextLength: size,
                masterKey: masterKey
            )
        }
    }

    private static func readSummary(_ reader: VLTReader) throws -> BackupSummary {
        guard try reader.readUInt8() == VLT.RecordType.summary.rawValue else { throw VLT.Failure.damaged("summary") }
        let length = try reader.readUInt64()
        guard length < 1 << 24 else { throw VLT.Failure.damaged("summary") }
        let data = try reader.read(Int(length))
        let summary = try BackupJSON.decoder().decode(BackupSummary.self, from: data)
        guard summary.backupID == reader.header.backupID else { throw VLT.Failure.mixedBackups }
        return summary
    }

    private static func read(
        urls: [URL], password: String, cancel: BackupCancellation, progress: Progress,
        sink makeSink: (String, UInt64) throws -> BackupFileSink
    ) throws -> ReadResult {
        let reader = try VLTReader(urls: urls, password: password)
        let summary = try readSummary(reader)
        var seen: [String: (size: UInt64, sha: String)] = [:]
        var done: Int64 = 0

        while true {
            try cancel.check()
            let type = try reader.readUInt8()
            switch VLT.RecordType(rawValue: type) {
            case .file:
                let path = try reader.readString()
                guard isSafe(path), seen[path] == nil else { throw VLT.Failure.damaged("path") }
                let size = try reader.readUInt64()
                let sink = try makeSink(path, size)
                do {
                    var remaining = size
                    while remaining > 0 {
                        try cancel.check()
                        let count = Int(min(remaining, UInt64(readBlock)))
                        try autoreleasepool {
                            let block = try reader.read(count)
                            try sink.append(block)
                        }
                        remaining -= UInt64(count)
                        done += Int64(count)
                        progress(done, summary.plainBytes)
                    }
                    seen[path] = (size, try sink.finish())
                } catch {
                    sink.abort()
                    throw error
                }

            case .manifest:
                let length = try reader.readUInt64()
                guard length < 1 << 30 else { throw VLT.Failure.damaged("manifest") }
                let data = try reader.read(Int(length))
                let manifest = try BackupJSON.decoder().decode(BackupManifest.self, from: data)
                guard try reader.readUInt8() == VLT.RecordType.end.rawValue else { throw VLT.Failure.damaged("end") }
                try reader.verifyNothingAfterEnd()
                // Every listed file must be present with the same size and checksum, and nothing extra.
                guard manifest.entries.count == seen.count else { throw VLT.Failure.damaged("file list") }
                for entry in manifest.entries {
                    guard let found = seen[entry.path], found.size == entry.size, found.sha == entry.sha256 else {
                        throw VLT.Failure.damaged(entry.path)
                    }
                }
                return ReadResult(summary: summary, manifest: manifest)

            default:
                throw VLT.Failure.damaged("record \(type)")
            }
        }
    }

    /// Restored files may only land inside Media/ or Thumbnails/.
    static func isSafe(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\") else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return false }
        return path.hasPrefix(VaultDirectory.media.rawValue + "/")
            || path.hasPrefix(VaultDirectory.thumbnails.rawValue + "/")
    }
}
