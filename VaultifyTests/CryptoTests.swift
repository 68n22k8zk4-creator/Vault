import XCTest
import CryptoKit
@testable import Vaultify

final class CryptoTests: XCTestCase {
    /// Published PBKDF2-HMAC-SHA256 vector ("password" / "salt", 1 and 4096 iterations).
    func testPBKDF2KnownVectors() throws {
        let one = try PBKDF2.deriveKey(password: "password", salt: Data("salt".utf8), iterations: 1, length: 32)
        XCTAssertEqual(hex(one), "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        let many = try PBKDF2.deriveKey(password: "password", salt: Data("salt".utf8), iterations: 4096, length: 32)
        XCTAssertEqual(hex(many), "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    func testSealOpenRoundTripAndAAD() throws {
        let key = SymmetricKey(size: .bits256)
        let message = Data("vault".utf8)
        let sealed = try VaultCrypto.seal(message, key: key, aad: Data("a".utf8))
        XCTAssertEqual(try VaultCrypto.open(sealed, key: key, aad: Data("a".utf8)), message)
        XCTAssertThrowsError(try VaultCrypto.open(sealed, key: key, aad: Data("b".utf8)))
        XCTAssertThrowsError(try VaultCrypto.open(sealed, key: SymmetricKey(size: .bits256), aad: Data("a".utf8)))
    }

    func testBigEndianHelpers() {
        XCTAssertEqual(UInt32(0x0102_0304).bigEndianData, Data([1, 2, 3, 4]))
        XCTAssertEqual(UInt64(bigEndianData: UInt64(42).bigEndianData), 42)
        XCTAssertNil(UInt32(bigEndianData: Data([1, 2])))
    }
}

final class EncryptedFileTests: XCTestCase {
    private let key = SymmetricKey(size: .bits256)

    private func encrypt(_ plain: Data, in folder: TempFolder) throws -> URL {
        let source = folder.file("plain.bin")
        try plain.write(to: source)
        let destination = folder.file("cipher.vef")
        _ = try EncryptedFile.encrypt(source: source, destination: destination, masterKey: key)
        return destination
    }

    func testRoundTripSizes() throws {
        let folder = try TempFolder()
        let chunk = EncryptedFile.defaultChunkSize
        for size in [0, 1, chunk - 1, chunk, chunk + 1, 3 * chunk + 777] {
            let plain = randomData(size)
            let url = try encrypt(plain, in: folder)
            let reader = try EncryptedFileReader(url: url, masterKey: key)
            XCTAssertEqual(reader.plaintextLength, UInt64(size), "size \(size)")
            XCTAssertEqual(try reader.readAll(), plain, "size \(size)")
        }
    }

    func testRandomAccessMatchesPlaintext() throws {
        let folder = try TempFolder()
        let plain = randomData(EncryptedFile.defaultChunkSize * 2 + 5000)
        let reader = try EncryptedFileReader(url: try encrypt(plain, in: folder), masterKey: key)
        for (offset, length) in [(0, 10), (EncryptedFile.defaultChunkSize - 3, 10), (plain.count - 7, 7)] {
            let expected = plain.subdata(in: offset..<(offset + length))
            XCTAssertEqual(try reader.read(offset: UInt64(offset), length: length), expected)
        }
    }

    func testWrongKeyAndTamperingAreRejected() throws {
        let folder = try TempFolder()
        let plain = randomData(EncryptedFile.defaultChunkSize + 100)
        let url = try encrypt(plain, in: folder)

        let wrong = try EncryptedFileReader(url: url, masterKey: SymmetricKey(size: .bits256))
        XCTAssertThrowsError(try wrong.readAll())

        try flipBit(in: url, at: UInt64(EncryptedFile.headerSize + 50))
        let tampered = try EncryptedFileReader(url: url, masterKey: key)
        XCTAssertThrowsError(try tampered.chunk(at: 0))
    }

    func testStreamWriterMatchesFileEncryption() throws {
        let folder = try TempFolder()
        let plain = randomData(EncryptedFile.defaultChunkSize * 2 + 123)
        let destination = folder.file("streamed.vef")
        let writer = try EncryptedFileStreamWriter(destination: destination, plaintextLength: UInt64(plain.count), masterKey: key)
        var offset = 0
        while offset < plain.count {
            let end = min(plain.count, offset + 300_001)
            try writer.append(plain.subdata(in: offset..<end))
            offset = end
        }
        let digest = try writer.finish()
        XCTAssertEqual(digest, hex(Data(SHA256.hash(data: plain))))
        XCTAssertEqual(try EncryptedFileReader(url: destination, masterKey: key).readAll(), plain)
    }

    func testEncryptionThroughput() throws {
        let folder = try TempFolder()
        let source = folder.file("big.bin")
        try randomData(32 << 20).write(to: source)
        let destination = folder.file("big.vef")
        measure {
            try? FileManager.default.removeItem(at: destination)
            _ = try? EncryptedFile.encrypt(source: source, destination: destination, masterKey: key)
        }
        XCTAssertEqual(try EncryptedFileReader(url: destination, masterKey: key).plaintextLength, 32 << 20)
    }
}
