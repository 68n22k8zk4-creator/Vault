import Foundation
import CryptoKit
import Observation

/// On-device self-checks of the platform pieces Vaultify depends on. Lives in Settings → Diagnostics.
@MainActor
@Observable
final class DiagnosticsModel {
    enum Status: Equatable {
        case pending
        case running
        case passed(String)
        case failed(String)
    }

    enum Check: String, CaseIterable, Identifiable {
        case storage, aes, vef, pbkdf2, kdfSpeed, database, biometrics
        var id: String { rawValue }

        var title: String {
            switch self {
            case .storage: return L10n.Diagnostics.checkStorage
            case .aes: return L10n.Diagnostics.checkAES
            case .vef: return L10n.Diagnostics.checkVEF
            case .pbkdf2: return L10n.Diagnostics.checkPBKDF2
            case .kdfSpeed: return L10n.Diagnostics.checkKDFSpeed
            case .database: return L10n.Diagnostics.checkDatabase
            case .biometrics: return L10n.Diagnostics.checkBiometrics
            }
        }
    }

    private(set) var statuses: [Check: Status] = [:]
    private(set) var isRunning = false

    func status(of check: Check) -> Status {
        statuses[check] ?? .pending
    }

    func runAll(services: Services?) async {
        guard !isRunning else { return }
        isRunning = true
        let temporary = services?.storage.url(for: .temporary)
            ?? FileManager.default.temporaryDirectory
        let background: [Check] = [.storage, .aes, .vef, .pbkdf2, .kdfSpeed]
        for check in background {
            statuses[check] = .running
            let result = await Task.detached(priority: .userInitiated) {
                Self.perform(check, temporary: temporary)
            }.value
            statuses[check] = result
        }
        if let database = services?.database {
            statuses[.database] = .passed("\(database.itemCount())")
        } else {
            statuses[.database] = .failed("—")
        }
        isRunning = false
    }

    func runBiometrics() async {
        let kind = BiometricAuth.availableKind()
        guard kind != .none else {
            statuses[.biometrics] = .failed(kind.displayName)
            return
        }
        statuses[.biometrics] = .running
        if let error = await BiometricAuth.authenticate(reason: L10n.Diagnostics.biometricsReason) {
            statuses[.biometrics] = .failed(error)
        } else {
            statuses[.biometrics] = .passed(kind.displayName)
        }
    }

    // MARK: - Checks (run off the main thread)

    nonisolated private static func perform(_ check: Check, temporary: URL) -> Status {
        do {
            switch check {
            case .storage: return try checkStorage(temporary)
            case .aes: return try checkAES()
            case .vef: return try checkVEF(temporary)
            case .pbkdf2: return try checkPBKDF2Vector()
            case .kdfSpeed: return try checkKDFSpeed()
            case .database, .biometrics: return .pending
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    nonisolated private static func checkStorage(_ temporary: URL) throws -> Status {
        let file = temporary.appendingPathComponent("selftest-\(UUID().uuidString).bin")
        let payload = PBKDF2.randomBytes(64 * 1024)
        try FileStore.writeAtomically(payload, to: file)
        let readBack = try Data(contentsOf: file)
        FileStore.removeIfExists(file)
        return readBack == payload ? .passed("64 KB") : .failed("read != write")
    }

    nonisolated private static func checkAES() throws -> Status {
        let key = SymmetricKey(size: .bits256)
        let message = PBKDF2.randomBytes(1024 * 1024)
        let sealed = try VaultCrypto.seal(message, key: key)
        guard try VaultCrypto.open(sealed, key: key) == message else { return .failed("round trip") }
        var tampered = sealed
        tampered[tampered.startIndex + tampered.count / 2] ^= 0xFF
        let detected = (try? VaultCrypto.open(tampered, key: key)) == nil
        return detected ? .passed("1 MB · tag OK") : .failed("tamper not detected")
    }

    /// 3.5 MB through the real .vef writer/reader: full decrypt, random access, tamper detection.
    nonisolated private static func checkVEF(_ temporary: URL) throws -> Status {
        let master = SymmetricKey(size: .bits256)
        let plain = temporary.appendingPathComponent("vef-plain-\(UUID().uuidString)")
        let encrypted = temporary.appendingPathComponent("vef-\(UUID().uuidString).vef")
        defer {
            FileStore.removeIfExists(plain)
            FileStore.removeIfExists(encrypted)
        }
        let payload = PBKDF2.randomBytes(3 * 1024 * 1024 + 512 * 1024)
        try FileStore.writeAtomically(payload, to: plain)
        let result = try EncryptedFile.encrypt(source: plain, destination: encrypted, masterKey: master)

        let expectedHash = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        guard result.sha256 == expectedHash else { return .failed("sha256") }

        let reader = try EncryptedFileReader(url: encrypted, masterKey: master)
        guard try reader.readAll() == payload else { return .failed("full read") }
        let offset = 1_048_000
        guard try reader.read(offset: UInt64(offset), length: 5000) == payload.subdata(in: offset..<(offset + 5000)) else {
            return .failed("random access")
        }

        var bytes = try Data(contentsOf: encrypted)
        bytes[bytes.startIndex + EncryptedFile.headerSize + 10] ^= 0x01
        try bytes.write(to: encrypted)
        let tamperedReader = try EncryptedFileReader(url: encrypted, masterKey: master)
        let detected = (try? tamperedReader.chunk(at: 0)) == nil
        return detected ? .passed("3.5 MB · seek · tag OK") : .failed("tamper not detected")
    }

    nonisolated private static func checkPBKDF2Vector() throws -> Status {
        let expected = "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
        let derived = try PBKDF2.deriveKey(password: "password", salt: Data("salt".utf8), iterations: 1, length: 32)
        return derived.hexString == expected ? .passed("RFC vector") : .failed(derived.hexString)
    }

    nonisolated private static func checkKDFSpeed() throws -> Status {
        let start = Date()
        _ = try PBKDF2.deriveKey(password: "speed-test", salt: PBKDF2.randomBytes(32))
        let milliseconds = Int(Date().timeIntervalSince(start) * 1000)
        return .passed(L10n.Diagnostics.milliseconds(milliseconds))
    }
}
