import Foundation
import CryptoKit

/// `.vef` — Vaultify Encrypted File. One stored media file.
///
/// Layout:
/// ```
/// header (64 bytes): "VEF1" | version u8 | chunkSize u32 | plaintextLength u64 | salt 16 | reserved
/// chunk i:           ciphertext (≤ chunkSize) | tag 16
/// ```
/// File key = HKDF(masterKey, salt, "vaultify.vef.v1"). Nonce = 0x00000000 ‖ i (big endian).
/// AAD = header ‖ i ‖ isLast — chunks cannot be reordered, swapped between files or truncated.
/// Fixed-size chunks allow random access, so video can be played without decrypting to disk.
enum EncryptedFile {
    static let magic = Data("VEF1".utf8)
    static let version: UInt8 = 1
    static let headerSize = 64
    static let tagSize = 16
    static let defaultChunkSize = 1 << 20

    struct Header {
        var chunkSize: Int
        var plaintextLength: UInt64
        var salt: Data

        var encoded: Data {
            var data = Data()
            data.append(EncryptedFile.magic)
            data.append(EncryptedFile.version)
            data.append(UInt32(chunkSize).bigEndianData)
            data.append(plaintextLength.bigEndianData)
            data.append(salt)
            data.append(Data(count: EncryptedFile.headerSize - data.count))
            return data
        }

        init(chunkSize: Int, plaintextLength: UInt64, salt: Data) {
            self.chunkSize = chunkSize
            self.plaintextLength = plaintextLength
            self.salt = salt
        }

        init(decoding data: Data) throws {
            guard data.count == EncryptedFile.headerSize,
                  data.prefix(4) == EncryptedFile.magic,
                  data[data.startIndex + 4] == EncryptedFile.version,
                  let chunk = UInt32(bigEndianData: data.subdata(in: 5..<9)),
                  let length = UInt64(bigEndianData: data.subdata(in: 9..<17)),
                  chunk > 0
            else { throw VaultError.unsupportedFormat }
            chunkSize = Int(chunk)
            plaintextLength = length
            salt = data.subdata(in: 17..<33)
        }

        var chunkCount: Int {
            plaintextLength == 0 ? 1 : Int((plaintextLength + UInt64(chunkSize) - 1) / UInt64(chunkSize))
        }
    }

    struct EncryptionResult {
        let plaintextLength: UInt64
        let sha256: String
    }

    static func fileKey(master: SymmetricKey, salt: Data) -> SymmetricKey {
        VaultCrypto.subkey(from: master, salt: salt, info: "vaultify.vef.v1")
    }

    static func aad(header: Data, index: Int, isLast: Bool) -> Data {
        var data = header
        data.append(UInt64(index).bigEndianData)
        data.append(UInt8(isLast ? 1 : 0))
        return data
    }

    // MARK: - Encrypt

    /// Streams `source` into an encrypted `destination`, computing SHA-256 of the plaintext on the way.
    /// The destination is written to a temp file first and moved into place only when complete.
    @discardableResult
    static func encrypt(source: URL, destination: URL, masterKey: SymmetricKey, chunkSize: Int = defaultChunkSize) throws -> EncryptionResult {
        let length = UInt64(FileStore.fileSize(source))
        let header = Header(chunkSize: chunkSize, plaintextLength: length, salt: PBKDF2.randomBytes(16))
        let headerData = header.encoded
        let key = fileKey(master: masterKey, salt: header.salt)

        let partial = destination.appendingPathExtension("partial")
        try FileStore.ensureParentExists(of: partial)
        FileStore.removeIfExists(partial)
        guard FileManager.default.createFile(
            atPath: partial.path, contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        ) else { throw VaultError.storageUnavailable("create") }

        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: partial)
        var hasher = SHA256()

        do {
            try output.write(contentsOf: headerData)
            let count = header.chunkCount
            for index in 0..<count {
                try autoreleasepool {
                    let plain = try input.read(upToCount: chunkSize) ?? Data()
                    hasher.update(data: plain)
                    let isLast = index == count - 1
                    let nonce = try VaultCrypto.nonce(prefix: 0, counter: UInt64(index))
                    let box = try AES.GCM.seal(plain, using: key, nonce: nonce,
                                               authenticating: aad(header: headerData, index: index, isLast: isLast))
                    try output.write(contentsOf: box.ciphertext)
                    try output.write(contentsOf: box.tag)
                }
            }
            try output.synchronize()
            try output.close()
        } catch {
            try? output.close()
            FileStore.removeIfExists(partial)
            throw error
        }

        try FileStore.moveIntoPlace(from: partial, to: destination)
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return EncryptionResult(plaintextLength: length, sha256: digest)
    }

    /// Encrypts in-memory data (thumbnails, small files).
    static func encrypt(data: Data, destination: URL, masterKey: SymmetricKey) throws {
        let temp = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".plain")
        try FileStore.ensureParentExists(of: temp)
        try data.write(to: temp, options: .completeFileProtectionUntilFirstUserAuthentication)
        defer { FileStore.removeIfExists(temp) }
        try encrypt(source: temp, destination: destination, masterKey: masterKey)
    }
}

/// Random-access reader for `.vef` files. Not thread-safe; one reader per consumer.
final class EncryptedFileReader {
    let header: EncryptedFile.Header
    private let handle: FileHandle
    private let headerData: Data
    private let key: SymmetricKey
    private var cachedIndex: Int?
    private var cachedChunk = Data()

    var plaintextLength: UInt64 { header.plaintextLength }

    init(url: URL, masterKey: SymmetricKey) throws {
        let fileHandle = try FileHandle(forReadingFrom: url)
        guard let data = try fileHandle.read(upToCount: EncryptedFile.headerSize) else {
            try? fileHandle.close()
            throw VaultError.fileCorrupted
        }
        let decoded: EncryptedFile.Header
        do {
            decoded = try EncryptedFile.Header(decoding: data)
        } catch {
            try? fileHandle.close()
            throw error
        }
        handle = fileHandle
        headerData = data
        header = decoded
        key = EncryptedFile.fileKey(master: masterKey, salt: decoded.salt)
    }

    deinit {
        try? handle.close()
    }

    /// Decrypts and authenticates one chunk.
    func chunk(at index: Int) throws -> Data {
        if cachedIndex == index { return cachedChunk }
        let count = header.chunkCount
        guard index >= 0, index < count else { throw VaultError.fileCorrupted }

        let isLast = index == count - 1
        let plainSize: Int
        if isLast {
            plainSize = Int(header.plaintextLength - UInt64(index) * UInt64(header.chunkSize))
        } else {
            plainSize = header.chunkSize
        }
        let stride = UInt64(header.chunkSize + EncryptedFile.tagSize)
        let offset = UInt64(EncryptedFile.headerSize) + UInt64(index) * stride
        try handle.seek(toOffset: offset)
        guard let sealed = try handle.read(upToCount: plainSize + EncryptedFile.tagSize),
              sealed.count == plainSize + EncryptedFile.tagSize else {
            throw VaultError.fileCorrupted
        }
        do {
            let nonce = try VaultCrypto.nonce(prefix: 0, counter: UInt64(index))
            let box = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: sealed.prefix(plainSize),
                tag: sealed.suffix(EncryptedFile.tagSize)
            )
            let plain = try AES.GCM.open(box, using: key,
                                         authenticating: EncryptedFile.aad(header: headerData, index: index, isLast: isLast))
            cachedIndex = index
            cachedChunk = plain
            return plain
        } catch {
            throw VaultError.fileCorrupted
        }
    }

    /// Reads `length` plaintext bytes starting at `offset` (clamped to the file end).
    func read(offset: UInt64, length: Int) throws -> Data {
        guard offset < header.plaintextLength, length > 0 else { return Data() }
        let end = min(header.plaintextLength, offset + UInt64(length))
        var result = Data(capacity: Int(end - offset))
        var position = offset
        while position < end {
            let index = Int(position / UInt64(header.chunkSize))
            let block = try chunk(at: index)
            let start = Int(position - UInt64(index) * UInt64(header.chunkSize))
            let take = min(block.count - start, Int(end - position))
            result.append(block.subdata(in: start..<(start + take)))
            position += UInt64(take)
        }
        return result
    }

    func readAll() throws -> Data {
        try read(offset: 0, length: Int(header.plaintextLength))
    }

    /// Decrypts the whole file to `destination` (for export / share), verifying every chunk.
    func decrypt(to destination: URL) throws {
        try FileStore.ensureParentExists(of: destination)
        FileStore.removeIfExists(destination)
        guard FileManager.default.createFile(
            atPath: destination.path, contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        ) else { throw VaultError.storageUnavailable("create") }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        for index in 0..<header.chunkCount {
            try autoreleasepool {
                try output.write(contentsOf: self.chunk(at: index))
            }
        }
    }
}

/// Writes a `.vef` from a stream of plaintext whose total length is known up front
/// (restore from a backup: no plaintext copy ever touches the disk).
final class EncryptedFileStreamWriter {
    private let header: EncryptedFile.Header
    private let headerData: Data
    private let key: SymmetricKey
    private let output: FileHandle
    private let partial: URL
    private let destination: URL
    private var buffer = Data()
    private var index = 0
    private var written: UInt64 = 0
    private var hasher = SHA256()

    init(destination: URL, plaintextLength: UInt64, masterKey: SymmetricKey) throws {
        self.destination = destination
        header = EncryptedFile.Header(chunkSize: EncryptedFile.defaultChunkSize, plaintextLength: plaintextLength,
                                      salt: PBKDF2.randomBytes(16))
        headerData = header.encoded
        key = EncryptedFile.fileKey(master: masterKey, salt: header.salt)
        partial = destination.appendingPathExtension("partial")
        try FileStore.ensureParentExists(of: partial)
        FileStore.removeIfExists(partial)
        guard FileManager.default.createFile(
            atPath: partial.path, contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        ) else { throw VaultError.storageUnavailable("create") }
        output = try FileHandle(forWritingTo: partial)
        try output.write(contentsOf: headerData)
    }

    func append(_ data: Data) throws {
        hasher.update(data: data)
        written += UInt64(data.count)
        buffer.append(data)
        while buffer.count >= header.chunkSize, index < header.chunkCount - 1 {
            let chunk = buffer.prefix(header.chunkSize)
            try seal(Data(chunk), isLast: false)
            buffer.removeFirst(header.chunkSize)
        }
    }

    /// Seals the last chunk, moves the file into place and returns the plaintext SHA-256.
    func finish() throws -> String {
        guard written == header.plaintextLength else { throw VaultError.fileCorrupted }
        try seal(buffer, isLast: true)
        buffer.removeAll()
        try output.synchronize()
        try output.close()
        try FileStore.moveIntoPlace(from: partial, to: destination)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func abort() {
        try? output.close()
        FileStore.removeIfExists(partial)
    }

    private func seal(_ plain: Data, isLast: Bool) throws {
        let nonce = try VaultCrypto.nonce(prefix: 0, counter: UInt64(index))
        let box = try AES.GCM.seal(plain, using: key, nonce: nonce,
                                   authenticating: EncryptedFile.aad(header: headerData, index: index, isLast: isLast))
        try output.write(contentsOf: box.ciphertext)
        try output.write(contentsOf: box.tag)
        index += 1
    }
}
