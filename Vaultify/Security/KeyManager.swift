import Foundation
import CryptoKit
import LocalAuthentication
import Security

/// Owns the vault master key (MK).
///
/// - `Keys/keystore.json` holds MK sealed with a key derived from the PIN (PBKDF2). This works
///   with any certificate: re-signing the app never loses access, the PIN always opens the vault.
/// - The Keychain holds an optional copy of MK guarded by Face ID / Touch ID — a fast path only.
final class KeyManager {
    struct Keystore: Codable {
        var version: Int
        var kdf: String
        var iterations: UInt32
        var salt: Data
        var wrappedKey: Data
        var pinLength: Int
        var createdAt: Date
        /// nil in keystores written before stage 5 = numeric.
        var alphanumeric: Bool?
    }

    private let keystoreURL: URL
    private let keychainService: String
    private let keychainAccount = "vault-master-key"

    init(storage: StorageManager) {
        keystoreURL = storage.url(for: .keys).appendingPathComponent("keystore.json")
        keychainService = (Bundle.main.bundleIdentifier ?? "com.vaultify.app") + ".keys"
    }

    var isSetUp: Bool {
        FileManager.default.fileExists(atPath: keystoreURL.path)
    }

    var pinLength: Int {
        (try? loadKeystore().pinLength) ?? 6
    }

    var isAlphanumeric: Bool {
        (try? loadKeystore())?.alphanumeric ?? false
    }

    // MARK: - PIN

    /// Creates a fresh master key and seals it with the PIN. Returns the master key.
    func createVault(pin: String) throws -> SymmetricKey {
        let masterKey = SymmetricKey(size: .bits256)
        try writeKeystore(masterKey: masterKey, pin: pin)
        Log.security.info("Vault keystore created")
        return masterKey
    }

    /// Derives the PIN key and opens the master key. Throws `.wrongPIN` on mismatch.
    func unlock(pin: String) throws -> SymmetricKey {
        let keystore = try loadKeystore()
        let kek = try pinKey(pin: pin, salt: keystore.salt, iterations: keystore.iterations)
        do {
            let raw = try VaultCrypto.open(keystore.wrappedKey, key: kek, aad: Data("vaultify-mk-v1".utf8))
            return SymmetricKey(data: raw)
        } catch {
            throw VaultError.wrongPIN
        }
    }

    func changePIN(old: String, new: String) throws {
        let masterKey = try unlock(pin: old)
        try writeKeystore(masterKey: masterKey, pin: new)
    }

    private func writeKeystore(masterKey: SymmetricKey, pin: String) throws {
        let salt = PBKDF2.randomBytes(32)
        let iterations = PBKDF2.defaultIterations
        let kek = try pinKey(pin: pin, salt: salt, iterations: iterations)
        let wrapped = try VaultCrypto.seal(VaultCrypto.keyData(masterKey), key: kek, aad: Data("vaultify-mk-v1".utf8))
        let keystore = Keystore(
            version: 1, kdf: "pbkdf2-hmac-sha256", iterations: iterations,
            salt: salt, wrappedKey: wrapped, pinLength: pin.count, createdAt: Date(),
            alphanumeric: !pin.allSatisfy(\.isNumber)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileStore.writeAtomically(encoder.encode(keystore), to: keystoreURL)
    }

    private func loadKeystore() throws -> Keystore {
        guard isSetUp else { throw VaultError.keystoreMissing }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Keystore.self, from: Data(contentsOf: keystoreURL))
        } catch {
            throw VaultError.keystoreCorrupted
        }
    }

    private func pinKey(pin: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        try SymmetricKey(data: PBKDF2.deriveKey(password: pin, salt: salt, iterations: iterations))
    }

    // MARK: - Biometric fast path (Keychain)

    /// Stores MK in the Keychain, readable only after Face ID / Touch ID on this device.
    func storeBiometricCopy(of masterKey: SymmetricKey) throws {
        removeBiometricCopy()
        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            .biometryCurrentSet,
            &accessError
        ) else {
            throw VaultError.cryptoFailure("access control")
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrAccessControl as String: access,
            kSecValueData as String: VaultCrypto.keyData(masterKey)
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw VaultError.cryptoFailure("keychain \(status)")
        }
    }

    /// Reads MK from the Keychain; iOS shows the Face ID prompt. Call off the main thread.
    func loadBiometricCopy(reason: String) -> SymmetricKey? {
        let context = LAContext()
        context.localizedReason = reason
        context.localizedFallbackTitle = ""
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, data.count == 32 else {
            if status != errSecUserCanceled {
                Log.security.notice("Biometric key unavailable: \(status, privacy: .public)")
            }
            return nil
        }
        return SymmetricKey(data: data)
    }

    var hasBiometricCopy: Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecUseAuthenticationContext as String: context
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    func removeBiometricCopy() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}
