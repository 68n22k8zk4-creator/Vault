import SwiftUI

/// Passcode input for both kinds of passcode: 6-digit PIN pad or an alphanumeric password field.
struct PasscodeEntryView: View {
    let alphanumeric: Bool
    let length: Int
    var biometry: BiometryKind = .none
    var isDisabled = false
    var shakes: CGFloat = 0
    var onBiometric: (() -> Void)?
    let onSubmit: (String) -> Void

    @State private var pin = ""
    @State private var password = ""
    @FocusState private var focused: Bool
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        if alphanumeric {
            passwordField
        } else {
            PinPadView(pin: $pin, length: length, biometry: biometry, isDisabled: isDisabled,
                       shakes: shakes, onBiometric: onBiometric) { entered in
                pin = ""
                onSubmit(entered)
            }
        }
    }

    private var passwordField: some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                SecureField(L10n.Security.passwordPlaceholder, text: $password)
                    .focused($focused)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(submitPassword)
                    .foregroundStyle(palette.textPrimary)
                Button(action: submitPassword) {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(password.isEmpty ? palette.textSecondary : palette.accent)
                }
                .disabled(password.isEmpty || isDisabled)
                .accessibilityLabel(L10n.Common.done)
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surface))
            .modifier(ShakeEffect(shakes: shakes))

            if biometry != .none, let onBiometric {
                Button(action: onBiometric) {
                    Label(biometry.displayName, systemImage: biometry == .touchID ? "touchid" : "faceid")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accentSoft)
                }
            }
        }
        .disabled(isDisabled)
        .onAppear { focused = biometry == .none }
    }

    private func submitPassword() {
        guard !password.isEmpty else { return }
        let value = password
        password = ""
        onSubmit(value)
    }
}
