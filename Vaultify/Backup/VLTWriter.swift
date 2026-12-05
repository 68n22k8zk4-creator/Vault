import Foundation
import CryptoKit

/// Streams the encrypted backup into one or more part files in the chosen folder.
/// Parts are named `Name.part001.vlt`…; a backup that fits in one part is renamed to `Name.vlt`.
final class VLTWriter {
    let backupID: UUID
    private let directory: URL
    private let baseName: String
    private let partSize: Int64?
    private let createdAt = Date()
    private let salt: Data
    private let wrappedKey: Data
    private let dataKey: SymmetricKey
    private let macKey: SymmetricKey

    private var parts: [URL] = []
    /// Parts already handed to the user (moved off the iPhone); their headers keep part count 0.
    private var handedOff = Set<Int>()

    /// Low-space mode: called (on the writing thread) with each finished part except the last.
    /// It returns once the user saved the part elsewhere; the local file is then deleted.
    /// Readers take the part count from the last part's header.
    var handOff: ((URL, Int) throws -> Void)?
    private var handle: FileHandle?
    private var partBytes: Int64 = 0
    private var counter: UInt64 = 0
    private var buffer = Data()

    init(directory: URL, baseName: String, password: String, partSize: Int64?) throws {
        self.directory = directory
        self.baseName = baseName
        self.partSize = partSize
        let id = UUID()
        let newSalt = PBKDF2.randomBytes(32)
        let key = SymmetricKey(size: .bits256)
        let passwordKey = try VLT.passwordKey(password, salt: newSalt, iterations: VLT.iterations)
        backupID = id
        salt = newSalt
        dataKey = key
        wrappedKey = try VLT.wrap(dataKey: key, with: passwordKey, backupID: id)
        macKey = VLT.macKey(dataKey: key, backupID: id)
        try openPart()
    }

    /// Total bytes written so far, across parts.
    private(set) var totalBytes: Int64 = 0

    func write(_ data: Data) throws {
        buffer.append(data)
        while buffer.count > VLT.chunkSize {
            let chunk = Data(buffer.prefix(VLT.chunkSize))
            buffer = Data(buffer.dropFirst(VLT.chunkSize))
            try flush(chunk, isFinal: false)
        }
    }

    /// Writes the final chunk, fixes the part count in every header and returns the part URLs.
    var partCount: Int { parts.count }

    /// Parts still on this iPhone (all of them, or only the last one in low-space mode).
    func finish() throws -> [URL] {
        try flush(buffer, isFinal: true)
        buffer.removeAll()
        try closePart()
        let count = UInt16(parts.count)
        for (index, url) in parts.enumerated() where !handedOff.contains(index) {
            let header = makeHeader(index: index, count: count)
            let file = try FileHandle(forUpdating: url)
            try file.seek(toOffset: 0)
            try file.write(contentsOf: header)
            try file.synchronize()
            try file.close()
        }
        if parts.count == 1 && handedOff.isEmpty {
            let single = directory.appendingPathComponent("\(baseName).\(VLT.fileExtension)")
            FileStore.removeIfExists(single)
            try FileManager.default.moveItem(at: parts[0], to: single)
            parts = [single]
        }
        return parts.enumerated().filter { !handedOff.contains($0.offset) }.map { $0.element }
    }

    /// Cancels: closes and deletes every part written so far.
    func abort() {
        try? handle?.close()
        handle = nil
        for (index, url) in parts.enumerated() where !handedOff.contains(index) {
            FileStore.removeIfExists(url)
        }
        parts.removeAll()
    }

    // MARK: - Internals

    private func flush(_ plain: Data, isFinal: Bool) throws {
        let box = try AES.GCM.seal(
            plain, using: dataKey,
            nonce: VLT.nonce(counter: counter),
            authenticating: VLT.aad(backupID: backupID, counter: counter, isFinal: isFinal)
        )
        var record = UInt32(plain.count).bigEndianData
        record.append(box.ciphertext)
        record.append(box.tag)

        if let partSize, partBytes > Int64(VLT.headerSize), partBytes + Int64(record.count) > partSize {
            try closePart()
            if let handOff {
                let index = parts.count - 1
                try handOff(parts[index], index)
                handedOff.insert(index)
                FileStore.removeIfExists(parts[index])
            }
            try openPart()
        }
        try handle?.write(contentsOf: record)
        partBytes += Int64(record.count)
        totalBytes += Int64(record.count)
        counter += 1
    }

    private func openPart() throws {
        let url = directory.appendingPathComponent(VLT.partName(base: baseName, index: parts.count))
        FileStore.removeIfExists(url)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw VaultError.storageUnavailable(url.lastPathComponent)
        }
        let file = try FileHandle(forWritingTo: url)
        // Placeholder header (part count is patched in `finish`).
        try file.write(contentsOf: makeHeader(index: parts.count, count: 0))
        handle = file
        parts.append(url)
        partBytes = Int64(VLT.headerSize)
        totalBytes += Int64(VLT.headerSize)
    }

    private func closePart() throws {
        try handle?.synchronize()
        try handle?.close()
        handle = nil
    }

    private func makeHeader(index: Int, count: UInt16) -> Data {
        VLT.Header(
            backupID: backupID,
            partIndex: UInt16(index),
            partCount: count,
            createdAt: createdAt,
            chunkSize: UInt32(VLT.chunkSize),
            iterations: VLT.iterations,
            salt: salt,
            wrappedKey: wrappedKey
        ).encoded(macKey: macKey)
    }
}
