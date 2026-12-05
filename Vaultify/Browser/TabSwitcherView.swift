import SwiftUI

struct TabSwitcherView: View {
    @Environment(BrowserManager.self) private var browser
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 14) {
                    ForEach(browser.tabs) { tab in
                        card(tab)
                    }
                }
                .padding(16)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Browser.tabs)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { browser.newTab(isPrivate: true); dismiss() } label: {
                        Label(L10n.Browser.newPrivateTab, systemImage: "eyeglasses")
                    }
                    Spacer()
                    Button { browser.newTab(); dismiss() } label: {
                        Label(L10n.Browser.newTab, systemImage: "plus")
                    }
                }
            }
        }
    }

    private func card(_ tab: BrowserTab) -> some View {
        let isCurrent = tab.id == browser.currentTab?.id
        return Button {
            browser.select(tab)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    palette.surfaceElevated
                    if let snapshot = tab.snapshot {
                        Image(uiImage: snapshot).resizable().scaledToFill()
                    } else {
                        Image(systemName: tab.isPrivate ? "eyeglasses" : "globe")
                            .font(.system(size: 28))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .frame(height: 190)
                .clipped()
                HStack(spacing: 6) {
                    if tab.isPrivate {
                        Image(systemName: "eyeglasses").foregroundStyle(palette.accentSoft)
                    }
                    Text(tab.isBlank ? L10n.Browser.startPage : tab.displayTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(10)
            }
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isCurrent ? palette.accent : palette.hairline, lineWidth: isCurrent ? 2 : 1)
            )
            .overlay(alignment: .topTrailing) {
                Button { browser.close(tab) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.black.opacity(0.55)))
                }
                .padding(8)
                .accessibilityLabel(L10n.Browser.closeTab)
            }
        }
        .buttonStyle(.plain)
    }
}
