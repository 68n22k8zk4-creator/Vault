import Foundation
import CommonCrypto

/// PBKDF2-HMAC-SHA256 from the system CommonCrypto library (no third-party code).
enum PBKDF2 {
    enum Failure: Error {
        case derivationFailed(Int32)
    }

    /// Iteration count for user passwords (.vlt backups, PIN-wrapped master key).
    static let defaultIterations: UInt32 = 600_000

    static func deriveKey(password: String, salt: Data, iterations: UInt32 = defaultIterations, length: Int = 32) throws -> Data {
        let passwordLength = password.utf8.count
        var derived = Data(count: length)

        let status: Int32 = derived.withUnsafeMutableBytes { derivedBuffer in
            salt.withUnsafeBytes { saltBuffer in
                password.withCString { passwordPointer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordPointer,
                        passwordLength,
                        saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        derivedBuffer.bindMemory(to: UInt8.self).baseAddress,
                        length
                    )
                }
            }
        }

        guard status == Int32(kCCSuccess) else {
            throw Failure.derivationFailed(status)
        }
        return derived
    }

    /// Cryptographically secure random bytes (salts, keys).
    static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let result = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        precondition(result == errSecSuccess, "SecRandomCopyBytes failed")
        return Data(bytes)
    }
}

extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
