import XCTest
@testable import Vaultify

/// The `.vlt` container: parts, password, tampering, truncation.
final class BackupFormatTests: XCTestCase {
    private let password = "correct horse battery"

    /// Writes `data` as one stream; small part size forces several parts (chunks are 4 MiB).
    private func write(_ data: Data, in folder: TempFolder, partSize: Int64? = 5_000_000) throws -> [URL] {
        let writer = try VLTWriter(directory: folder.url, baseName: "test", password: password, partSize: partSize)
        var offset = 0
        while offset < data.count {
            let end = min(data.count, offset + 1_000_003)
            try writer.write(data.subdata(in: offset..<end))
            offset = end
        }
        return try writer.finish()
    }

    private func readAll(_ urls: [URL], password: String? = nil, count: Int) throws -> Data {
        let reader = try VLTReader(urls: urls, password: password ?? self.password)
        let data = try reader.read(count)
        try reader.verifyNothingAfterEnd()
        return data
    }

    func testMultiPartRoundTripInAnyOrder() throws {
        let folder = try TempFolder()
        let data = randomData(9 << 20)
        let parts = try write(data, in: folder)
        XCTAssertEqual(parts.count, 3)
        XCTAssertTrue(parts[0].lastPathComponent.hasPrefix("test.part001"))
        XCTAssertEqual(try readAll(parts, count: data.count), data)
        XCTAssertEqual(try readAll(Array(parts.reversed()), count: data.count), data)
    }

    func testSinglePartIsRenamed() throws {
        let folder = try TempFolder()
        let data = randomData(100_000)
        let parts = try write(data, in: folder, partSize: nil)
        XCTAssertEqual(parts.map(\.lastPathComponent), ["test.vlt"])
        XCTAssertEqual(try readAll(parts, count: data.count), data)
    }

    func testWrongPassword() throws {
        let folder = try TempFolder()
        let parts = try write(randomData(1000), in: folder)
        XCTAssertThrowsError(try VLTReader(urls: parts, password: "nope")) { error in
            guard case VLT.Failure.wrongPassword = error else { return XCTFail("\(error)") }
        }
    }

    func testMissingPart() throws {
        let folder = try TempFolder()
        let parts = try write(randomData(9 << 20), in: folder)
        XCTAssertThrowsError(try VLTReader(urls: [parts[0], parts[2]], password: password)) { error in
            guard case VLT.Failure.missingParts(let missing) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(missing, [1])
        }
    }

    func testMixedBackups() throws {
        let first = try TempFolder(), second = try TempFolder()
        let a = try write(randomData(9 << 20), in: first)
        let b = try write(randomData(9 << 20), in: second)
        XCTAssertThrowsError(try VLTReader(urls: [a[0], b[1], a[2]], password: password)) { error in
            guard case VLT.Failure.mixedBackups = error else { return XCTFail("\(error)") }
        }
    }

    func testTamperedChunkIsDetected() throws {
        let folder = try TempFolder()
        let data = randomData(9 << 20)
        let parts = try write(data, in: folder)
        try flipBit(in: parts[1], at: UInt64(VLT.headerSize + 1000))
        XCTAssertThrowsError(try readAll(parts, count: data.count)) { error in
            guard case VLT.Failure.damaged = error else { return XCTFail("\(error)") }
        }
    }

    func testTamperedHeaderIsDetected() throws {
        let folder = try TempFolder()
        let parts = try write(randomData(9 << 20), in: folder)
        try flipBit(in: parts[2], at: 30)  // createdAt field, covered by the HMAC
        XCTAssertThrowsError(try VLTReader(urls: parts, password: password))
    }

    func testTruncatedBackupIsDetected() throws {
        let folder = try TempFolder()
        let data = randomData(9 << 20)
        let parts = try write(data, in: folder)
        let last = parts[2]
        let handle = try FileHandle(forUpdating: last)
        let end = try handle.seekToEnd()
        try handle.truncate(atOffset: end - 10)
        try handle.close()
        XCTAssertThrowsError(try readAll(parts, count: data.count)) { error in
            guard case VLT.Failure.truncated = error else { return XCTFail("\(error)") }
        }
    }

    /// Low-space mode: finished parts are moved away one by one; only the last header knows the part count.
    func testHandedOffPartsStillRestore() throws {
        let folder = try TempFolder(), saved = try TempFolder()
        let data = randomData(9 << 20)
        let writer = try VLTWriter(directory: folder.url, baseName: "low", password: password, partSize: 5_000_000)
        writer.handOff = { url, _ in
            try FileManager.default.copyItem(at: url, to: saved.file(url.lastPathComponent))
        }
        var offset = 0
        while offset < data.count {
            let end = min(data.count, offset + 1_000_003)
            try writer.write(data.subdata(in: offset..<end))
            offset = end
        }
        let remaining = try writer.finish()
        XCTAssertEqual(remaining.count, 1, "only the last part stays on the device")
        XCTAssertEqual(writer.partCount, 3)
        for url in remaining { try FileManager.default.copyItem(at: url, to: saved.file(url.lastPathComponent)) }
        let all = try FileManager.default.contentsOfDirectory(at: saved.url, includingPropertiesForKeys: nil)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(try readAll(all, count: data.count), data)
        // Without the last part the backup is reported incomplete, not silently short.
        let withoutLast = all.filter { !$0.lastPathComponent.contains("part003") }
        XCTAssertThrowsError(try VLTReader(urls: withoutLast, password: password))
    }

    func testRestorePathsStayInsideVault() {
        XCTAssertTrue(BackupEngine.isSafe("Media/Photos/a/bc/x.vef"))
        XCTAssertTrue(BackupEngine.isSafe("Thumbnails/ab/x.vef"))
        for bad in ["", "/Media/x", "Media/../Keys/keystore.json", "Keys/keystore.json", "Media//x", "Media/./x",
                    "Database/Vaultify.store", "Media\\x"] {
            XCTAssertFalse(BackupEngine.isSafe(bad), bad)
        }
    }
}
