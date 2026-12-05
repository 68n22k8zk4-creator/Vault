import SwiftUI

/// Applies theme, language and services, then shows the vault flow or a startup error.
struct RootView: View {
    let app: AppEnvironment
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let palette = app.theme.palette(systemScheme: systemScheme)
        content
            .environment(\.vaultPalette, palette)
            .environment(app.theme)
            .environment(app.localization)
            .environment(app.router)
            .environment(\.locale, app.localization.locale)
            .dynamicTypeSize(app.theme.scale.dynamicTypeSize)
            .preferredColorScheme(app.theme.theme.preferredScheme)
            .tint(palette.accent)
    }

    @ViewBuilder
    private var content: some View {
        if let services = app.services {
            VaultFlowView()
                .environment(services.security)
                .environment(services.importer)
                .environment(services.toasts)
                .environment(services.browser)
                .environment(services.player)
                .environment(\.services, services)
                .modelContainer(services.database.container)
                .onOpenURL { url in
                    services.importer.handleOpenedURL(url)
                }
        } else {
            StartupErrorView(message: app.startupError ?? "")
        }
    }
}

/// Onboarding → lock → main UI. The main UI stays alive under the lock screen so tabs keep their state.
struct VaultFlowView: View {
    @Environment(SecurityManager.self) private var security
    @Environment(ThemeManager.self) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.services) private var services
    @State private var hasUnlockedOnce = false

    var body: some View {
        ZStack {
            if !security.isSetUp {
                OnboardingView()
                    .transition(.opacity)
            } else {
                if hasUnlockedOnce {
                    MainTabView()
                    PlayerOverlay()
                }
                if security.isLocked {
                    LockScreenView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            if scenePhase != .active && !security.isAuthenticating && security.isSetUp {
                PrivacyCoverView()
                    .zIndex(2)
            }
        }
        .modifier(CaptureShield())
        .animation(theme.spring, value: security.isLocked)
        .animation(theme.spring, value: security.isSetUp)
        .onChange(of: security.isLocked) { _, locked in
            if locked {
                services?.player.handleVaultLocked()
                services?.thumbnails.purgeCache()
            } else {
                hasUnlockedOnce = true
                services?.repository.purgeExpiredTrash()
                services?.backups.refreshReminder()
                Task {
                    await services?.importer.processPendingExternal()
                    await services?.downloads.processPendingImports()
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            security.handleScenePhase(phase)
        }
    }
}

/// Shown in the app switcher and while the app is inactive, so no content is ever captured.
struct PrivacyCoverView: View {
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(palette.accentSoft)
                Text(verbatim: "Vaultify")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
            }
        }
    }
}

struct StartupErrorView: View {
    let message: String
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(VaultPalette.warning)
                Text(L10n.Errors.startupTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                Text(message)
                    .font(.footnote.monospaced())
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                Text(L10n.Errors.startupHint)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
    }
}
