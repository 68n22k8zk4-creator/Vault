import SwiftUI

/// First launch: welcome → create PIN → confirm PIN → Face ID → backup note.
struct OnboardingView: View {
    private enum Step: Int, Comparable {
        case welcome, createPIN, confirmPIN, biometrics, backup

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    @Environment(SecurityManager.self) private var security
    @Environment(ThemeManager.self) private var theme
    @Environment(\.vaultPalette) private var palette

    @State private var step: Step = .welcome
    @State private var pin = ""
    @State private var firstPIN = ""
    @State private var shakes: CGFloat = 0
    @State private var mismatch = false
    @State private var enableBiometrics = false
    @State private var isCreating = false
    @State private var errorText: String?

    private let pinLength = 6

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if !palette.reduceEffects {
                RadialGradient(colors: [palette.accent.opacity(0.2), .clear],
                               center: .top, startRadius: 0, endRadius: 460)
                    .ignoresSafeArea()
            }
            Group {
                switch step {
                case .welcome: welcome
                case .createPIN: pinStep(title: L10n.Onboarding.createPIN, hint: L10n.Onboarding.createPINHint)
                case .confirmPIN: pinStep(title: L10n.Onboarding.confirmPIN, hint: mismatch ? L10n.Onboarding.mismatch : nil)
                case .biometrics: biometricsStep
                case .backup: backupStep
                }
            }
            .padding(.horizontal, 24)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .id(step)
        }
        .animation(theme.spring, value: step)
    }

    // MARK: - Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image(systemName: "lock.square.stack.fill")
                .font(.system(size: 64, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(palette.accent)
            Text(verbatim: "Vaultify")
                .font(.system(.largeTitle, weight: .bold))
                .tracking(-0.8)
                .foregroundStyle(palette.textPrimary)
                .padding(.top, 24)
            Text(L10n.Onboarding.tagline)
                .font(.title3)
                .foregroundStyle(palette.textSecondary)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 18) {
                point("lock.shield", L10n.Onboarding.pointPrivacy)
                point("iphone", L10n.Onboarding.pointOffline)
                point("arrow.triangle.2.circlepath", L10n.Onboarding.pointBackup)
            }
            .padding(.top, 36)
            Spacer()
            Button(L10n.Onboarding.start) { step = .createPIN }
                .buttonStyle(.vaultPrimary)
                .padding(.bottom, 16)
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(palette.accentSoft)
                .frame(width: 26)
            Text(text)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func pinStep(title: String, hint: String?) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(hint ?? " ")
                .font(.subheadline)
                .foregroundStyle(mismatch && step == .confirmPIN ? VaultPalette.danger : palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .frame(minHeight: 40, alignment: .top)
            Spacer(minLength: 24)
            PinPadView(pin: $pin, length: pinLength, shakes: shakes) { entered in
                handlePIN(entered)
            }
            Spacer(minLength: 32)
        }
    }

    private var biometricsStep: some View {
        let kind = security.availableBiometry
        return VStack(spacing: 0) {
            Spacer()
            Image(systemName: kind == .touchID ? "touchid" : "faceid")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(L10n.Onboarding.biometricsTitle(kind.displayName))
                .font(.title2.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 28)
            Text(L10n.Onboarding.biometricsMessage)
                .font(.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            Spacer()
            VStack(spacing: 12) {
                Button(L10n.Onboarding.enable(kind.displayName)) {
                    enableBiometrics = true
                    step = .backup
                }
                .buttonStyle(.vaultPrimary)
                Button(L10n.Onboarding.notNow) {
                    enableBiometrics = false
                    step = .backup
                }
                .buttonStyle(.vaultSecondary)
            }
            .padding(.bottom, 16)
        }
    }

    private var backupStep: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "externaldrive.badge.checkmark")
                .font(.system(size: 64, weight: .light))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(palette.accentSoft)
            Text(L10n.Onboarding.backupTitle)
                .font(.title2.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.top, 28)
            Text(L10n.Onboarding.backupMessage)
                .font(.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(VaultPalette.danger)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
            }
            Spacer()
            Button {
                Task { await finish() }
            } label: {
                if isCreating {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text(L10n.Onboarding.creatingVault)
                    }
                } else {
                    Text(L10n.Onboarding.finish)
                }
            }
            .buttonStyle(.vaultPrimary)
            .disabled(isCreating)
            .padding(.bottom, 16)
        }
    }

    // MARK: - Logic

    private func handlePIN(_ entered: String) {
        switch step {
        case .createPIN:
            firstPIN = entered
            pin = ""
            mismatch = false
            step = .confirmPIN
        case .confirmPIN:
            if entered == firstPIN {
                pin = ""
                Haptics.success()
                step = security.availableBiometry == .none ? .backup : .biometrics
            } else {
                Haptics.error()
                mismatch = true
                withAnimation(.linear(duration: 0.4)) { shakes += 1 }
                pin = ""
            }
        default:
            break
        }
    }

    private func finish() async {
        guard !isCreating else { return }
        isCreating = true
        errorText = nil
        do {
            try await security.completeSetup(pin: firstPIN, enableBiometrics: enableBiometrics)
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
        }
        isCreating = false
    }
}
