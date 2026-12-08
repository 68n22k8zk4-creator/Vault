import Foundation
import CryptoKit

/// Reads a backup (all parts, in order), checking every header, chunk tag and the final marker.
final class VLTReader {
    let header: VLT.Header
    private let dataKey: SymmetricKey
    private let parts: [URL]
    private var partIndex = 0
    private var handle: FileHandle?
    private var counter: UInt64 = 0
    private var buffer = Data()
    private var offset = 0
    private var reachedFinal = false
    private(set) var bytesRead: Int64 = 0
    let totalBytes: Int64

    /// `urls` may be given in any order; the headers decide the order.
    init(urls: [URL], password: String) throws {
        var headers: [(VLT.Header, URL, Data)] = []
        for url in urls {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount: VLT.headerSize) else { throw VLT.Failure.notABackup }
            let decoded = try VLT.Header.decode(data)
            headers.append((decoded, url, data))
        }
        guard let first = headers.first?.0 else { throw VLT.Failure.notABackup }
        guard headers.allSatisfy({ $0.0.backupID == first.backupID }) else { throw VLT.Failure.mixedBackups }

        // Low-space backups only record the count in the last part's header; others carry 0.
        let count = Int(headers.map { $0.0.partCount }.max() ?? 0)
        guard count > 0 else { throw VLT.Failure.truncated }
        let present = Set(headers.map { Int($0.0.partIndex) })
        let missing = (0..<count).filter { !present.contains($0) }
        guard missing.isEmpty else { throw VLT.Failure.missingParts(missing) }

        let passwordKey = try VLT.passwordKey(password, salt: first.salt, iterations: first.iterations)
        let key = try VLT.unwrap(first.wrappedKey, with: passwordKey, backupID: first.backupID)
        let macKey = VLT.macKey(dataKey: key, backupID: first.backupID)
        for (_, _, raw) in headers where !VLT.Header.verifyMAC(raw, macKey: macKey) {
            throw VLT.Failure.damaged("header")
        }

        let ordered = headers.sorted { $0.0.partIndex < $1.0.partIndex }
        var unique: [URL] = []
        var seen = Set<UInt16>()
        for entry in ordered where seen.insert(entry.0.partIndex).inserted {
            unique.append(entry.1)
        }
        header = first
        dataKey = key
        parts = unique
        totalBytes = unique.reduce(0) { $0 + FileStore.fileSize($1) }
    }

    deinit {
        try? handle?.close()
    }

    var isFinished: Bool { reachedFinal && buffer.count == offset }

    /// After the end record: the final chunk must be the last thing in the last part.
    func verifyNothingAfterEnd() throws {
        guard reachedFinal, buffer.count == offset else { throw VLT.Failure.damaged("end") }
        let trailing = try handle?.read(upToCount: 1) ?? Data()
        guard trailing.isEmpty, partIndex >= parts.count - 1 else { throw VLT.Failure.damaged("trailing data") }
    }

    /// Exactly `count` bytes of the decrypted stream.
    func read(_ count: Int) throws -> Data {
        while buffer.count - offset < count {
            guard let chunk = try nextChunk() else { throw VLT.Failure.truncated }
            if offset > 0 {
                buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + offset))
                offset = 0
            }
            buffer.append(chunk)
        }
        let start = buffer.startIndex + offset
        let result = buffer.subdata(in: start..<(start + count))
        offset += count
        return result
    }

    func readUInt8() throws -> UInt8 { try read(1).first ?? 0 }
    func readUInt16() throws -> UInt16 { try UInt16(bigEndianData: read(2)) ?? 0 }
    func readUInt64() throws -> UInt64 { try UInt64(bigEndianData: read(8)) ?? 0 }

    func readString() throws -> String {
        let length = try Int(readUInt16())
        guard let text = try String(data: read(length), encoding: .utf8) else { throw VLT.Failure.damaged("name") }
        return text
    }

    // MARK: - Chunks

    private func nextChunk() throws -> Data? {
        if reachedFinal { return nil }
        while true {
            if handle == nil {
                guard partIndex < parts.count else { return nil }
                let file = try FileHandle(forReadingFrom: parts[partIndex])
                try file.seek(toOffset: UInt64(VLT.headerSize))
                handle = file
                bytesRead += Int64(VLT.headerSize)
            }
            let lengthData = try handle?.read(upToCount: 4) ?? Data()
            if !lengthData.isEmpty && lengthData.count < 4 { throw VLT.Failure.truncated }
            if lengthData.isEmpty {
                try handle?.close()
                handle = nil
                partIndex += 1
                continue
            }
            guard let length = UInt32(bigEndianData: lengthData), Int(length) <= Int(header.chunkSize) else {
                throw VLT.Failure.damaged("chunk length")
            }
            guard let sealed = try handle?.read(upToCount: Int(length) + VLT.tagSize),
                  sealed.count == Int(length) + VLT.tagSize else { throw VLT.Failure.truncated }
            bytesRead += Int64(4 + sealed.count)
            let plain = try open(sealed, length: Int(length))
            counter += 1
            return plain
        }
    }

    /// Tries the chunk as a regular one, then as the final one (the AAD tells them apart).
    private func open(_ sealed: Data, length: Int) throws -> Data {
        let box = try AES.GCM.SealedBox(
            nonce: VLT.nonce(counter: counter),
            ciphertext: sealed.prefix(length),
            tag: sealed.suffix(VLT.tagSize)
        )
        let id = header.backupID
        if let plain = try? AES.GCM.open(box, using: dataKey, authenticating: VLT.aad(backupID: id, counter: counter, isFinal: false)) {
            return plain
        }
        if let plain = try? AES.GCM.open(box, using: dataKey, authenticating: VLT.aad(backupID: id, counter: counter, isFinal: true)) {
            reachedFinal = true
            return plain
        }
        throw VLT.Failure.damaged("chunk \(counter)")
    }
}
