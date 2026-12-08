import SwiftUI

/// Floating capsule tab bar: Gallery · Folders · + · Browser · Settings.
struct GlassTabBar: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            tabButton(.gallery, symbol: "square.grid.2x2", selectedSymbol: "square.grid.2x2.fill", title: L10n.Tabs.gallery)
            tabButton(.folders, symbol: "folder", selectedSymbol: "folder.fill", title: L10n.Tabs.folders)
            addButton
            tabButton(.browser, symbol: "globe", selectedSymbol: "globe", title: L10n.Tabs.browser)
            tabButton(.settings, symbol: "gearshape", selectedSymbol: "gearshape.fill", title: L10n.Tabs.settings)
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        .background(GlassBackground(shape: Capsule()))
        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(palette.colorScheme == .dark ? 0.35 : 0.08), radius: 18, y: 8)
        .padding(.horizontal, 16)
    }

    private func tabButton(_ tab: AppTab, symbol: String, selectedSymbol: String, title: String) -> some View {
        let selected = router.selectedTab == tab
        return Button {
            router.select(tab)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: selected ? selectedSymbol : symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if tab == .settings && services?.backups.isReminderDue == true {
                            Circle()
                                .fill(VaultPalette.warning)
                                .frame(width: 7, height: 7)
                                .offset(x: 4, y: -1)
                                .accessibilityLabel(L10n.Backup.reminderBadge)
                        }
                    }
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var addButton: some View {
        Button {
            Haptics.impact(.medium)
            router.isAddMenuPresented = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(router.isAddMenuPresented ? 45 : 0))
                .frame(width: 52, height: 52)
                .background(Circle().fill(palette.accent))
                .shadow(color: palette.reduceEffects ? .clear : palette.accent.opacity(0.45), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(L10n.Tabs.add)
    }
}
