import SwiftUI

/// PIN entry: dots + numeric keypad. Calls `onComplete` when `length` digits are entered.
struct PinPadView: View {
    @Binding var pin: String
    let length: Int
    var biometry: BiometryKind = .none
    var isDisabled = false
    var shakes: CGFloat = 0
    var onBiometric: (() -> Void)?
    let onComplete: (String) -> Void

    @Environment(\.vaultPalette) private var palette

    private let rows: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]

    var body: some View {
        VStack(spacing: 44) {
            dots
                .modifier(ShakeEffect(shakes: shakes))
            VStack(spacing: 18) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 28) {
                        ForEach(row, id: \.self) { digit in key(digit) }
                    }
                }
                HStack(spacing: 28) {
                    biometricKey
                    key("0")
                    deleteKey
                }
            }
            .disabled(isDisabled)
            .opacity(isDisabled ? 0.4 : 1)
        }
    }

    private var dots: some View {
        HStack(spacing: 16) {
            ForEach(0..<length, id: \.self) { index in
                Circle()
                    .strokeBorder(palette.textPrimary.opacity(index < pin.count ? 0 : 0.35), lineWidth: 1.5)
                    .background(Circle().fill(index < pin.count ? palette.textPrimary : .clear))
                    .frame(width: 13, height: 13)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(pin.count) / \(length)")
    }

    private func key(_ digit: String) -> some View {
        Button {
            guard pin.count < length else { return }
            pin.append(digit)
            Haptics.impact(.light)
            if pin.count == length { onComplete(pin) }
        } label: {
            Text(digit)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 76, height: 76)
                .background(Circle().fill(palette.textPrimary.opacity(0.07)))
        }
        .buttonStyle(PinKeyStyle())
    }

    @ViewBuilder
    private var biometricKey: some View {
        if biometry != .none, let onBiometric {
            Button(action: onBiometric) {
                Image(systemName: biometry == .touchID ? "touchid" : (biometry == .opticID ? "opticid" : "faceid"))
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(palette.accentSoft)
                    .frame(width: 76, height: 76)
            }
            .buttonStyle(PinKeyStyle())
            .accessibilityLabel(biometry.displayName)
        } else {
            Color.clear.frame(width: 76, height: 76)
        }
    }

    private var deleteKey: some View {
        Button {
            guard !pin.isEmpty else { return }
            pin.removeLast()
            Haptics.selection()
        } label: {
            Image(systemName: "delete.left")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 76, height: 76)
        }
        .buttonStyle(PinKeyStyle())
        .accessibilityLabel(L10n.Lock.deleteDigit)
        .opacity(pin.isEmpty ? 0.3 : 1)
    }
}

private struct PinKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .brightness(configuration.isPressed ? 0.15 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
