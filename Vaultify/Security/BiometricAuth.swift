import Foundation
import LocalAuthentication

enum BiometryKind {
    case none, touchID, faceID, opticID

    var displayName: String {
        switch self {
        case .none: return L10n.Diagnostics.biometryNone
        case .touchID: return "Touch ID"
        case .faceID: return "Face ID"
        case .opticID: return "Optic ID"
        }
    }
}

/// Thin wrapper over LocalAuthentication. Keychain binding of the master key comes in stage 2b.
enum BiometricAuth {
    static func availableKind() -> BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        case .none: return .none
        @unknown default: return .none
        }
    }

    /// Returns `nil` on success or a readable error message.
    static func authenticate(reason: String) async -> String? {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
            return success ? nil : L10n.Common.failed
        } catch {
            return error.localizedDescription
        }
    }
}
