import SwiftUI

/// Sets a separate 4-digit PIN for a protected folder (entered twice).
struct FolderPINSetupSheet: View {
    let folder: Folder
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var first: String?
    @State private var shakes: CGFloat = 0
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(L10n.Common.cancel) { dismiss() }
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.top, 16)
            Spacer(minLength: 12)
            Text(first == nil ? L10n.Protection.newFolderPIN : L10n.Protection.repeatFolderPIN)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(errorText ?? folder.name)
                .font(.subheadline)
                .foregroundStyle(errorText == nil ? palette.textSecondary : VaultPalette.danger)
                .padding(.top, 6)
            Spacer(minLength: 16)
            PinPadView(pin: $pin, length: 4, shakes: shakes) { entered in
                handle(entered)
            }
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 24)
        .background(palette.background.ignoresSafeArea())
    }

    private func handle(_ entered: String) {
        pin = ""
        guard let first else {
            self.first = entered
            errorText = nil
            return
        }
        guard entered == first else {
            Haptics.error()
            errorText = L10n.Onboarding.mismatch
            self.first = nil
            withAnimation(.linear(duration: 0.4)) { shakes += 1 }
            return
        }
        do {
            try services?.folderLocks.setPIN(entered, for: folder.id)
            Haptics.success()
            services?.toasts.show(L10n.Protection.folderPINSet)
            dismiss()
        } catch {
            services?.toasts.error(error)
        }
    }
}
