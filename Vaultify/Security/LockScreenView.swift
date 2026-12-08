import SwiftUI

struct LockScreenView: View {
    @Environment(SecurityManager.self) private var security
    @Environment(\.vaultPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    @State private var pin = ""
    @State private var shakes: CGFloat = 0
    @State private var message: String?
    @State private var isWorking = false
    @State private var showForgot = false

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                header
                Spacer(minLength: 32)
                if security.isAlphanumericPasscode {
                    PasscodeEntryView(
                        alphanumeric: true,
                        length: security.pinLength,
                        biometry: security.biometricsEnabled ? security.availableBiometry : .none,
                        isDisabled: isWorking || isLockedOut,
                        shakes: shakes,
                        onBiometric: { Task { await tryBiometrics() } },
                        onSubmit: { entered in Task { await submit(entered) } }
                    )
                } else {
                    PinPadView(
                        pin: $pin,
                        length: security.pinLength,
                        biometry: security.biometricsEnabled ? security.availableBiometry : .none,
                        isDisabled: isWorking || isLockedOut,
                        shakes: shakes,
                        onBiometric: { Task { await tryBiometrics() } },
                        onComplete: { entered in Task { await submit(entered) } }
                    )
                }
                Spacer(minLength: 24)
                Button(L10n.Lock.forgot) { showForgot = true }
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 24)
        }
        .alert(L10n.Lock.forgotTitle, isPresented: $showForgot) {
            Button(L10n.Common.ok, role: .cancel) {}
        } message: {
            Text(L10n.Lock.forgotMessage)
        }
        .task {
            if security.biometricsEnabled && scenePhase == .active {
                await tryBiometrics()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && security.isLocked && security.biometricsEnabled {
                Task { await tryBiometrics() }
            }
        }
    }

    private var isLockedOut: Bool {
        if let until = security.lockoutUntil { return until > Date() }
        return false
    }

    private var background: some View {
        ZStack {
            palette.background
            if !palette.reduceEffects {
                RadialGradient(
                    colors: [palette.accent.opacity(0.22), .clear],
                    center: .topLeading, startRadius: 0, endRadius: 420
                )
            }
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(spacing: 0) {
            ZStack {
                ProgressRing(progress: isWorking ? 1 : Double(pin.count) / Double(max(security.pinLength, 1)))
                    .frame(width: 96, height: 96)
                Image(systemName: "lock")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
            }
            .animation(.easeOut(duration: 0.2), value: pin.count)

            Text(verbatim: "Vaultify")
                .font(.title.weight(.bold))
                .tracking(-0.6)
                .foregroundStyle(palette.textPrimary)
                .padding(.top, 28)

            statusLine
                .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if let until = security.lockoutUntil, until > Date() {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(until.timeIntervalSince(context.date)))
                Text(L10n.Lock.lockedOut(Self.format(seconds: remaining)))
                    .font(.subheadline)
                    .foregroundStyle(VaultPalette.warning)
            }
        } else if isWorking {
            Text(L10n.Lock.unlocking)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        } else {
            Text(message ?? L10n.Lock.enterPIN)
                .font(.subheadline)
                .foregroundStyle(message == nil ? palette.textSecondary : VaultPalette.danger)
        }
    }

    private func submit(_ entered: String) async {
        isWorking = true
        let result = await security.unlock(pin: entered)
        isWorking = false
        switch result {
        case .success:
            Haptics.success()
            message = nil
            pin = ""
        case .wrongPIN(let left):
            fail(L10n.Lock.attemptsLeft(left))
        case .lockedOut:
            fail(nil)
        case .failure(let text):
            fail(text)
        }
    }

    private func fail(_ text: String?) {
        Haptics.error()
        message = text
        withAnimation(.linear(duration: 0.4)) { shakes += 1 }
        pin = ""
    }

    private func tryBiometrics() async {
        guard !isWorking, !isLockedOut else { return }
        if await security.unlockWithBiometrics() {
            Haptics.success()
            pin = ""
            message = nil
        }
    }

    private static func format(seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
