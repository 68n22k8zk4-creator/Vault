import Foundation
import CryptoKit

/// Small, audited set of crypto helpers. Everything is AES-256-GCM + HKDF-SHA256 from CryptoKit.
enum VaultCrypto {
    /// Derives an independent 256-bit key from the master key.
    static func subkey(from master: SymmetricKey, salt: Data, info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: master,
            salt: salt,
            info: Data(info.utf8),
            outputByteCount: 32
        )
    }

    /// Seals data, returning nonce ‖ ciphertext ‖ tag.
    static func seal(_ data: Data, key: SymmetricKey, aad: Data = Data()) throws -> Data {
        do {
            let box = try AES.GCM.seal(data, using: key, authenticating: aad)
            guard let combined = box.combined else { throw VaultError.cryptoFailure("combined") }
            return combined
        } catch let error as VaultError {
            throw error
        } catch {
            throw VaultError.cryptoFailure(error.localizedDescription)
        }
    }

    static func open(_ combined: Data, key: SymmetricKey, aad: Data = Data()) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw VaultError.cryptoFailure(error.localizedDescription)
        }
    }

    /// 12-byte nonce from a 4-byte prefix and an 8-byte big-endian counter.
    static func nonce(prefix: UInt32, counter: UInt64) throws -> AES.GCM.Nonce {
        var bytes = prefix.bigEndianData
        bytes.append(counter.bigEndianData)
        return try AES.GCM.Nonce(data: bytes)
    }

    static func keyData(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }
}

extension FixedWidthInteger {
    /// Big-endian byte representation.
    var bigEndianData: Data {
        withUnsafeBytes(of: self.bigEndian) { Data($0) }
    }

    init?(bigEndianData data: Data) {
        guard data.count == MemoryLayout<Self>.size else { return nil }
        var value: Self = 0
        for byte in data {
            value = (value << 8) | Self(byte)
        }
        self = value
    }
}
