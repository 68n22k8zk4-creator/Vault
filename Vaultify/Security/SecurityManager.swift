import Foundation
import CryptoKit
import Observation
import SwiftUI

enum AutoLockDelay: Int, CaseIterable, Identifiable {
    case immediately = 0
    case seconds30 = 30
    case minute1 = 60
    case minutes5 = 300
    case minutes15 = 900

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .immediately: return L10n.Security.lockImmediately
        case .seconds30: return L10n.Security.lockSeconds(30)
        case .minute1: return L10n.Security.lockMinutes(1)
        case .minutes5: return L10n.Security.lockMinutes(5)
        case .minutes15: return L10n.Security.lockMinutes(15)
        }
    }
}

enum UnlockResult: Equatable {
    case success
    case wrongPIN(attemptsBeforeLockout: Int)
    case lockedOut(until: Date)
    case failure(String)
}

/// Lock state of the vault and the master key held in memory while unlocked.
@MainActor
@Observable
final class SecurityManager {
    private enum Keys {
        static let autoLock = "vaultify.autoLock"
        static let biometrics = "vaultify.biometrics"
        static let failedAttempts = "vaultify.failedAttempts"
        static let lockoutUntil = "vaultify.lockoutUntil"
        static let onboardingDone = "vaultify.onboardingDone"
        static let privateViewing = "vaultify.privateViewing"
        static let hideOnCapture = "vaultify.hideOnCapture"
    }

    static let freeAttempts = 5

    let keys: KeyManager
    private let defaults = UserDefaults.standard
    @ObservationIgnored private var masterKeyStorage: SymmetricKey?
    @ObservationIgnored private var backgroundedAt: Date?

    private(set) var isLocked = true
    private(set) var isSetUp = false
    private(set) var biometricsEnabled = false
    private(set) var lockoutUntil: Date?
    /// Set while the Face ID / Touch ID sheet is up, so the privacy cover does not fight it.
    private(set) var isAuthenticating = false

    var autoLock: AutoLockDelay = .immediately {
        didSet { defaults.set(autoLock.rawValue, forKey: Keys.autoLock) }
    }

    /// Private viewing: no playback positions, no "recently viewed", browser opens private tabs only.
    private(set) var privateViewing = false
    /// Covers the app while the screen is recorded or mirrored.
    var hideOnCapture = true {
        didSet { defaults.set(hideOnCapture, forKey: Keys.hideOnCapture) }
    }
    /// Hidden items and hidden folders were revealed with Face ID / PIN in this session (reset on lock).
    private(set) var hiddenRevealed = false
    /// Protected folders opened in this session (reset on lock).
    private(set) var unlockedFolderIDs: Set<UUID> = []
    private(set) var isAlphanumericPasscode = false

    init(keys: KeyManager) {
        self.keys = keys
        let done = UserDefaults.standard.bool(forKey: Keys.onboardingDone)
        isSetUp = done && keys.isSetUp
        biometricsEnabled = UserDefaults.standard.bool(forKey: Keys.biometrics)
        autoLock = AutoLockDelay(rawValue: UserDefaults.standard.integer(forKey: Keys.autoLock)) ?? .immediately
        lockoutUntil = UserDefaults.standard.object(forKey: Keys.lockoutUntil) as? Date
        privateViewing = UserDefaults.standard.bool(forKey: Keys.privateViewing)
        hideOnCapture = UserDefaults.standard.object(forKey: Keys.hideOnCapture) as? Bool ?? true
        isAlphanumericPasscode = keys.isAlphanumeric
    }

    /// Master key, available only while unlocked.
    var masterKey: SymmetricKey? { isLocked ? nil : masterKeyStorage }

    var pinLength: Int { keys.pinLength }

    var availableBiometry: BiometryKind { BiometricAuth.availableKind() }

    // MARK: - Setup

    func completeSetup(pin: String, enableBiometrics: Bool) async throws {
        let manager = keys
        let raw = try await Task.detached(priority: .userInitiated) {
            try VaultCrypto.keyData(manager.createVault(pin: pin))
        }.value
        let key = SymmetricKey(data: raw)
        masterKeyStorage = key
        isLocked = false
        if enableBiometrics {
            try? keys.storeBiometricCopy(of: key)
            biometricsEnabled = keys.hasBiometricCopy
        } else {
            biometricsEnabled = false
        }
        defaults.set(biometricsEnabled, forKey: Keys.biometrics)
        defaults.set(true, forKey: Keys.onboardingDone)
        resetFailures()
        isSetUp = true
    }

    // MARK: - Unlock

    func unlock(pin: String) async -> UnlockResult {
        if let until = lockoutUntil, until > Date() {
            return .lockedOut(until: until)
        }
        let manager = keys
        do {
            let raw = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.keyData(manager.unlock(pin: pin))
            }.value
            let key = SymmetricKey(data: raw)
            masterKeyStorage = key
            isLocked = false
            resetFailures()
            // Keychain may have been lost after re-signing with another certificate: re-bind silently.
            if biometricsEnabled && !keys.hasBiometricCopy {
                try? keys.storeBiometricCopy(of: key)
            }
            return .success
        } catch VaultError.wrongPIN {
            return registerFailure()
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    func unlockWithBiometrics() async -> Bool {
        guard biometricsEnabled, !isAuthenticating else { return false }
        if let until = lockoutUntil, until > Date() { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let manager = keys
        let reason = L10n.Lock.biometricReason
        let raw = await Task.detached(priority: .userInitiated) {
            manager.loadBiometricCopy(reason: reason).map(VaultCrypto.keyData)
        }.value
        guard let raw else { return false }
        masterKeyStorage = SymmetricKey(data: raw)
        isLocked = false
        resetFailures()
        return true
    }

    func lock() {
        masterKeyStorage = nil
        isLocked = true
        hiddenRevealed = false
        unlockedFolderIDs.removeAll()
    }

    // MARK: - Re-authentication for sensitive areas

    /// Checks the vault passcode without changing lock state (hidden items, protected folders, settings).
    func verifyPasscode(_ pin: String) async -> Bool {
        let manager = keys
        return await Task.detached(priority: .userInitiated) { (try? manager.unlock(pin: pin)) != nil }.value
    }

    /// Face ID / Touch ID confirmation for sensitive areas (no key is read).
    func confirmWithBiometrics(reason: String) async -> Bool {
        guard biometricsEnabled else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        return await BiometricAuth.authenticate(reason: reason) == nil
    }

    func revealHidden() { hiddenRevealed = true }
    func concealHidden() { hiddenRevealed = false }
    func markFolderUnlocked(_ id: UUID) { unlockedFolderIDs.insert(id) }

    func setPrivateViewing(_ enabled: Bool) {
        privateViewing = enabled
        defaults.set(enabled, forKey: Keys.privateViewing)
    }

    // MARK: - Settings

    /// Enabling requires the vault to be unlocked (the key must be in memory).
    func setBiometrics(enabled: Bool) {
        if enabled {
            guard let key = masterKey else { return }
            do {
                try keys.storeBiometricCopy(of: key)
                biometricsEnabled = true
            } catch {
                biometricsEnabled = false
            }
        } else {
            keys.removeBiometricCopy()
            biometricsEnabled = false
        }
        defaults.set(biometricsEnabled, forKey: Keys.biometrics)
    }

    func changePIN(old: String, new: String) async throws {
        let manager = keys
        try await Task.detached(priority: .userInitiated) { try manager.changePIN(old: old, new: new) }.value
        isAlphanumericPasscode = keys.isAlphanumeric
    }

    // MARK: - Scene phase (auto-lock)

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            guard !isLocked else { return }
            backgroundedAt = Date()
            if autoLock == .immediately { lock() }
        case .active:
            if let since = backgroundedAt, !isLocked,
               Date().timeIntervalSince(since) >= Double(autoLock.rawValue) {
                lock()
            }
            backgroundedAt = nil
        default:
            break
        }
    }

    // MARK: - Failures

    private func registerFailure() -> UnlockResult {
        let attempts = defaults.integer(forKey: Keys.failedAttempts) + 1
        defaults.set(attempts, forKey: Keys.failedAttempts)
        let over = attempts - Self.freeAttempts
        guard over >= 0 else {
            return .wrongPIN(attemptsBeforeLockout: Self.freeAttempts - attempts)
        }
        let delays: [TimeInterval] = [30, 60, 300, 900]
        let delay = delays[min(over, delays.count - 1)]
        let until = Date().addingTimeInterval(delay)
        lockoutUntil = until
        defaults.set(until, forKey: Keys.lockoutUntil)
        return .lockedOut(until: until)
    }

    private func resetFailures() {
        defaults.set(0, forKey: Keys.failedAttempts)
        defaults.removeObject(forKey: Keys.lockoutUntil)
        lockoutUntil = nil
    }
}
