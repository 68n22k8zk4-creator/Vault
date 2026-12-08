import SwiftUI

struct SecuritySettingsView: View {
    @Environment(SecurityManager.self) private var security
    @Environment(\.vaultPalette) private var palette
    @State private var showChangePIN = false

    var body: some View {
        @Bindable var security = security
        List {
            Section {
                let kind = security.availableBiometry
                if kind == .none {
                    SettingsRowLabel(symbol: "faceid", title: L10n.Security.biometricsUnavailable, detail: nil)
                } else {
                    Toggle(isOn: Binding(
                        get: { security.biometricsEnabled },
                        set: { security.setBiometrics(enabled: $0) }
                    )) {
                        SettingsRowLabel(symbol: kind == .touchID ? "touchid" : "faceid",
                                         title: L10n.Security.useBiometrics(kind.displayName), detail: nil)
                    }
                }
                Picker(selection: $security.autoLock) {
                    ForEach(AutoLockDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowLabel(symbol: "timer", title: L10n.Security.autoLock, detail: nil)
                }
                .pickerStyle(.navigationLink)
            }
            .listRowBackground(palette.surface)

            Section {
                Button {
                    showChangePIN = true
                } label: {
                    SettingsRowLabel(symbol: "key", title: L10n.Security.changePIN,
                                     detail: security.isAlphanumericPasscode ? L10n.Security.passwordKind : L10n.Security.pinKind)
                }
            } footer: {
                Text(L10n.Security.footer)
            }
            .listRowBackground(palette.surface)

            Section {
                Toggle(isOn: $security.hideOnCapture) {
                    SettingsRowLabel(symbol: "record.circle", title: L10n.Protection.hideOnCapture, detail: nil)
                }
                SettingsRowLabel(symbol: "rectangle.on.rectangle.slash", title: L10n.Protection.appSwitcherCover, detail: nil)
                SettingsRowLabel(symbol: "bell.slash", title: L10n.Protection.noNotificationContent, detail: nil)
            } footer: {
                Text(L10n.Protection.footer)
            }
            .listRowBackground(palette.surface)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Settings.security)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showChangePIN) {
            ChangePINView()
                .presentationBackground(palette.background)
        }
    }
}

/// Current passcode → new passcode (6 digits or a password of 8+ characters) → repeat.
/// The master key stays the same; only its wrapping changes.
private struct ChangePINView: View {
    private enum Step { case current, new, repeatNew }

    @Environment(SecurityManager.self) private var security
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .current
    @State private var current = ""
    @State private var newPIN = ""
    @State private var usePassword = false
    @State private var shakes: CGFloat = 0
    @State private var error: String?
    @State private var isWorking = false

    private static let minimumPasswordLength = 8

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(L10n.Common.cancel) { dismiss() }
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, 16)
            Spacer(minLength: 16)
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(error ?? hint)
                .font(.subheadline)
                .foregroundStyle(error == nil ? palette.textSecondary : VaultPalette.danger)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .frame(minHeight: 40, alignment: .top)
            if step == .new {
                Toggle(L10n.Security.usePassword, isOn: $usePassword)
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
            }
            Spacer(minLength: 16)
            PasscodeEntryView(
                alphanumeric: step == .current ? security.isAlphanumericPasscode : usePassword,
                length: step == .current ? security.pinLength : 6,
                isDisabled: isWorking,
                shakes: shakes
            ) { entered in
                Task { await handle(entered) }
            }
            .id("\(step)-\(usePassword)")
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 24)
    }

    private var title: String {
        switch step {
        case .current: return L10n.Security.currentPIN
        case .new: return L10n.Security.newPIN
        case .repeatNew: return L10n.Security.repeatPIN
        }
    }

    private var hint: String {
        step == .new && usePassword ? L10n.Security.passwordHint(Self.minimumPasswordLength) : " "
    }

    private func handle(_ entered: String) async {
        switch step {
        case .current:
            isWorking = true
            let ok = await security.verifyPasscode(entered)
            isWorking = false
            guard ok else {
                fail(L10n.Errors.wrongPIN)
                return
            }
            current = entered
            error = nil
            step = .new
        case .new:
            if usePassword && entered.count < Self.minimumPasswordLength {
                fail(L10n.Security.passwordHint(Self.minimumPasswordLength))
                return
            }
            newPIN = entered
            error = nil
            step = .repeatNew
        case .repeatNew:
            guard entered == newPIN else {
                fail(L10n.Onboarding.mismatch)
                step = .new
                return
            }
            isWorking = true
            do {
                try await security.changePIN(old: current, new: newPIN)
                Haptics.success()
                dismiss()
            } catch {
                fail(error.localizedDescription)
                step = .current
            }
            isWorking = false
        }
    }

    private func fail(_ text: String) {
        Haptics.error()
        error = text
        withAnimation(.linear(duration: 0.4)) { shakes += 1 }
    }
}
