import SwiftUI

/// Main UI: one NavigationStack per tab (state is preserved when switching) + the floating tab bar,
/// import progress and toasts.
struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(ImportService.self) private var importer
    @Environment(ToastCenter.self) private var toasts
    @Environment(SecurityManager.self) private var security
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            GalleryView()
                .tag(AppTab.gallery)
                .toolbar(.hidden, for: .tabBar)
            FoldersView()
                .tag(AppTab.folders)
                .toolbar(.hidden, for: .tabBar)
            BrowserView()
                .tag(AppTab.browser)
                .toolbar(.hidden, for: .tabBar)
            SettingsView()
                .tag(AppTab.settings)
                .toolbar(.hidden, for: .tabBar)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let progress = importer.progress {
                    ImportProgressPill(progress: progress)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if !router.hidesTabBar {
                    GlassTabBar()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, 6)
        }
        .overlay(alignment: .top) {
            if let toast = toasts.current {
                ToastView(toast: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: router.hidesTabBar)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: toasts.current)
        .animation(.easeOut(duration: 0.2), value: importer.progress)
        .ignoresSafeArea(.keyboard)
        .sheet(isPresented: $router.isAddMenuPresented, onDismiss: { router.startQueuedFlow() }) {
            AddMenuSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(palette.background)
        }
        .addFlowPresenter(flow: $router.activeFlow, folder: nil)
        .sheet(isPresented: restoreBinding) {
            RestoreBackupSheet(urls: services?.backups.pendingRestoreURLs ?? [])
                .presentationBackground(palette.background)
                .interactiveDismissDisabled(services?.backups.isRunning == true)
        }
    }

    /// Backups picked in "+" or opened from another app. Never shown over the lock screen.
    private var restoreBinding: Binding<Bool> {
        Binding(
            get: { !(services?.backups.pendingRestoreURLs.isEmpty ?? true) && !security.isLocked },
            set: { presented in
                if !presented { services?.backups.discardPendingRestore() }
            }
        )
    }
}

private struct ImportProgressPill: View {
    let progress: ImportService.Progress
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: Double(progress.completed + progress.failed), total: Double(max(progress.total, 1)))
                .tint(palette.accent)
                .frame(width: 90)
            Text(L10n.Import.progress(progress.completed + progress.failed, progress.total))
                .font(.mono(13))
                .foregroundStyle(palette.textPrimary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(GlassBackground(shape: Capsule()))
        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
    }
}

/// Space reserved at the bottom of scroll views so content can scroll above the floating tab bar.
enum TabBarMetrics {
    static let contentInset: CGFloat = 96
}
