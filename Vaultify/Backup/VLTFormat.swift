import Foundation
import CryptoKit

/// `.vlt` — Vaultify portable backup. Independent of the device, the certificate and the Keychain:
/// everything needed to open it is the password.
///
/// Part file:
/// ```
/// HEADER 512 bytes (plain): "VLTF" | version u16 | flags u16 | backupID 16 | partIndex u16 | partCount u16
///                           | createdAt u64 | chunkSize u32 | iterations u32 | salt 32 | wrappedKey 60
///                           | zero padding to 480 | HMAC-SHA256 32
/// CHUNKS: plainLength u32 | AES-256-GCM ciphertext | tag 16      (repeated)
/// ```
/// One logical stream runs across all parts. Chunk nonce = "VLT\0" ‖ global counter (u64, unique per key).
/// AAD = backupID ‖ counter ‖ isFinal — reordering, swapping parts or truncation are detected.
/// The decrypted stream holds records: summary, files (path + size + bytes), manifest, end.
enum VLT {
    static let magic = Data("VLTF".utf8)
    static let formatVersion: UInt16 = 1
    static let headerSize = 512
    static let macOffset = 480
    static let chunkSize = 4 << 20
    static let tagSize = 16
    static let iterations: UInt32 = 600_000
    static let fileExtension = "vlt"

    enum RecordType: UInt8 {
        case summary = 0x03
        case file = 0x01
        case manifest = 0x02
        case end = 0xFF
    }

    enum Failure: LocalizedError {
        case notABackup
        case newerFormat
        case wrongPassword
        case missingParts([Int])
        case mixedBackups
        case damaged(String)
        case truncated
        case cancelled

        var errorDescription: String? {
            switch self {
            case .notABackup: return L10n.Backup.errorNotBackup
            case .newerFormat: return L10n.Backup.errorNewerFormat
            case .wrongPassword: return L10n.Backup.errorWrongPassword
            case .missingParts(let parts): return L10n.Backup.errorMissingParts(parts.map { String($0 + 1) }.joined(separator: ", "))
            case .mixedBackups: return L10n.Backup.errorMixed
            case .damaged(let detail): return L10n.Backup.errorDamaged(detail)
            case .truncated: return L10n.Backup.errorTruncated
            case .cancelled: return L10n.Backup.cancelled
            }
        }
    }

    struct Header {
        var backupID: UUID
        var partIndex: UInt16
        var partCount: UInt16
        var createdAt: Date
        var chunkSize: UInt32
        var iterations: UInt32
        var salt: Data
        var wrappedKey: Data

        /// Header bytes with the MAC computed from the data key.
        func encoded(macKey: SymmetricKey) -> Data {
            var data = Data()
            data.append(VLT.magic)
            data.append(VLT.formatVersion.bigEndianData)
            data.append(UInt16(1).bigEndianData)  // flags: bit 0 = encrypted
            data.append(backupID.data)
            data.append(partIndex.bigEndianData)
            data.append(partCount.bigEndianData)
            data.append(UInt64(createdAt.timeIntervalSince1970).bigEndianData)
            data.append(chunkSize.bigEndianData)
            data.append(iterations.bigEndianData)
            data.append(salt)
            data.append(wrappedKey)
            data.append(Data(count: VLT.macOffset - data.count))
            let mac = HMAC<SHA256>.authenticationCode(for: data, using: macKey)
            data.append(Data(mac))
            return data
        }

        static func decode(_ data: Data) throws -> Header {
            guard data.count == VLT.headerSize, data.prefix(4) == VLT.magic else { throw Failure.notABackup }
            let bytes = Data(data)
            func field(_ start: Int, _ length: Int) -> Data { bytes.subdata(in: start..<(start + length)) }
            guard let version = UInt16(bigEndianData: field(4, 2)) else { throw Failure.notABackup }
            guard version <= VLT.formatVersion else { throw Failure.newerFormat }
            guard let partIndex = UInt16(bigEndianData: field(24, 2)),
                  let partCount = UInt16(bigEndianData: field(26, 2)),
                  let created = UInt64(bigEndianData: field(28, 8)),
                  let chunk = UInt32(bigEndianData: field(36, 4)),
                  let iterations = UInt32(bigEndianData: field(40, 4)),
                  chunk > 0, iterations > 0
            else { throw Failure.notABackup }
            return Header(
                backupID: UUID(data: field(8, 16)),
                partIndex: partIndex,
                partCount: partCount,
                createdAt: Date(timeIntervalSince1970: TimeInterval(created)),
                chunkSize: chunk,
                iterations: iterations,
                salt: field(44, 32),
                wrappedKey: field(76, 60)
            )
        }

        static func verifyMAC(_ data: Data, macKey: SymmetricKey) -> Bool {
            let body = data.prefix(VLT.macOffset)
            let mac = data.subdata(in: VLT.macOffset..<VLT.headerSize)
            return HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: body, using: macKey)
        }
    }

    // MARK: - Keys

    static func passwordKey(_ password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        SymmetricKey(data: try PBKDF2.deriveKey(password: password, salt: salt, iterations: iterations))
    }

    static func wrap(dataKey: SymmetricKey, with passwordKey: SymmetricKey, backupID: UUID) throws -> Data {
        try VaultCrypto.seal(VaultCrypto.keyData(dataKey), key: passwordKey, aad: backupID.data)
    }

    static func unwrap(_ wrapped: Data, with passwordKey: SymmetricKey, backupID: UUID) throws -> SymmetricKey {
        do {
            return SymmetricKey(data: try VaultCrypto.open(wrapped, key: passwordKey, aad: backupID.data))
        } catch {
            throw Failure.wrongPassword
        }
    }

    static func macKey(dataKey: SymmetricKey, backupID: UUID) -> SymmetricKey {
        VaultCrypto.subkey(from: dataKey, salt: backupID.data, info: "vaultify.vlt.header")
    }

    static func nonce(counter: UInt64) throws -> AES.GCM.Nonce {
        try VaultCrypto.nonce(prefix: 0x564C_5400, counter: counter)
    }

    static func aad(backupID: UUID, counter: UInt64, isFinal: Bool) -> Data {
        var data = backupID.data
        data.append(counter.bigEndianData)
        data.append(UInt8(isFinal ? 1 : 0))
        return data
    }

    static func partName(base: String, index: Int) -> String {
        String(format: "%@.part%03ld.%@", base, index + 1, fileExtension)
    }
}

extension UUID {
    var data: Data { withUnsafeBytes(of: uuid) { Data($0) } }

    init(data: Data) {
        var bytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &bytes) { buffer in
            buffer.copyBytes(from: data.prefix(16))
        }
        self.init(uuid: bytes)
    }
}
