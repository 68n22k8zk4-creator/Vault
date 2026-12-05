import SwiftUI

/// What a re-authentication unlocks.
enum ReauthTarget: Identifiable {
    case hidden
    case folder(Folder)
    case settings

    var id: String {
        switch self {
        case .hidden: return "hidden"
        case .folder(let folder): return "folder-\(folder.id.uuidString)"
        case .settings: return "settings"
        }
    }
}

/// Face ID first, then the folder's own PIN (if it has one) or the vault passcode.
struct ReauthSheet: View {
    let target: ReauthTarget
    let onSuccess: () -> Void

    @Environment(SecurityManager.self) private var security
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var shakes: CGFloat = 0
    @State private var isChecking = false
    @State private var errorText: String?

    private var folderPINID: UUID? {
        if case .folder(let folder) = target, services?.folderLocks.hasPIN(for: folder.id) == true { return folder.id }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(L10n.Common.cancel) { dismiss() }
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, 16)
            Spacer(minLength: 12)
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
            Text(errorText ?? subtitle)
                .font(.subheadline)
                .foregroundStyle(errorText == nil ? palette.textSecondary : VaultPalette.danger)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
                .frame(minHeight: 40, alignment: .top)
            Spacer(minLength: 16)
            PasscodeEntryView(
                alphanumeric: folderPINID == nil && security.isAlphanumericPasscode,
                length: folderPINID.flatMap { services?.folderLocks.pinLength(for: $0) } ?? security.pinLength,
                biometry: security.biometricsEnabled ? security.availableBiometry : .none,
                isDisabled: isChecking,
                shakes: shakes,
                onBiometric: { Task { await tryBiometrics() } },
                onSubmit: { entered in Task { await check(entered) } }
            )
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 24)
        .background(palette.background.ignoresSafeArea())
        .task { await tryBiometrics() }
    }

    private var symbol: String {
        switch target {
        case .hidden: return "eye.slash"
        case .folder: return "lock.rectangle.stack"
        case .settings: return "lock.shield"
        }
    }

    private var title: String {
        switch target {
        case .hidden: return L10n.Protection.hiddenTitle
        case .folder(let folder): return folder.name
        case .settings: return L10n.Protection.confirmTitle
        }
    }

    private var subtitle: String {
        folderPINID != nil ? L10n.Protection.enterFolderPIN : L10n.Lock.enterPIN
    }

    private func tryBiometrics() async {
        guard security.biometricsEnabled, !isChecking else { return }
        if await security.confirmWithBiometrics(reason: title) {
            succeed()
        }
    }

    private func check(_ entered: String) async {
        isChecking = true
        defer { isChecking = false }
        let ok: Bool
        if let folderID = folderPINID, let services {
            ok = await services.folderLocks.verify(entered, for: folderID)
        } else {
            ok = await security.verifyPasscode(entered)
        }
        if ok {
            succeed()
        } else {
            Haptics.error()
            errorText = L10n.Errors.wrongPIN
            withAnimation(.linear(duration: 0.4)) { shakes += 1 }
        }
    }

    private func succeed() {
        Haptics.success()
        onSuccess()
        dismiss()
    }
}

/// Placeholder shown instead of protected content until the user confirms.
struct LockedContentView: View {
    let title: String
    let action: () -> Void
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Button(L10n.Protection.unlock, action: action)
                .buttonStyle(.vaultPrimary)
                .frame(maxWidth: 220)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background.ignoresSafeArea())
    }
}

/// Covers the app while the screen is recorded, mirrored or shown via AirPlay.
struct CaptureShield: ViewModifier {
    @Environment(SecurityManager.self) private var security
    @Environment(\.vaultPalette) private var palette
    @State private var isCaptured = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isCaptured && security.hideOnCapture {
                    ZStack {
                        palette.background.ignoresSafeArea()
                        VStack(spacing: 12) {
                            Image(systemName: "record.circle")
                                .font(.system(size: 34))
                                .foregroundStyle(VaultPalette.danger)
                            Text(L10n.Protection.captureHidden)
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                    }
                }
            }
            .onAppear { isCaptured = UIScreen.main.isCaptured }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                isCaptured = UIScreen.main.isCaptured
            }
    }
}
