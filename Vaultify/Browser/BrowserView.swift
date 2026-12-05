import SwiftUI
import SwiftData

/// Browser tab: compact top bar (back, forward, address, tabs, menu), start page, web content,
/// and a floating "save media" button.
struct BrowserView: View {
    @Environment(BrowserManager.self) private var browser
    @Environment(\.vaultPalette) private var palette
    @Environment(\.services) private var services

    @State private var address = ""
    @State private var isEditing = false
    @FocusState private var addressFocused: Bool
    @State private var sheet: BrowserSheet?
    @State private var shareURL: ExportPayload?

    enum BrowserSheet: String, Identifiable {
        case tabs, bookmarks, history, downloads, saveMedia
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let tab = browser.currentTab {
                ZStack(alignment: .top) {
                    if tab.isBlank {
                        StartPageView { text in browser.open(text, in: tab) }
                    } else {
                        WebViewContainer(webView: tab.webView, bottomInset: TabBarMetrics.contentInset)
                            .id(tab.id)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    if tab.isLoading && tab.progress < 1 {
                        ProgressView(value: tab.progress)
                            .progressViewStyle(.linear)
                            .tint(palette.accent)
                            .frame(height: 2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !tab.isBlank {
                        Button { sheet = .saveMedia } label: {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 50, height: 50)
                                .background(Circle().fill(palette.accent))
                                .shadow(color: palette.reduceEffects ? .clear : palette.accent.opacity(0.4), radius: 10, y: 4)
                        }
                        .accessibilityLabel(L10n.Browser.saveMedia)
                        .padding(.trailing, 20)
                        .padding(.bottom, TabBarMetrics.contentInset + 8)
                    }
                }
            }
        }
        .background(palette.background.ignoresSafeArea())
        .onAppear {
            browser.seedQuickBookmarksIfNeeded()
            browser.ensureTab()
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .tabs: TabSwitcherView()
            case .bookmarks: BookmarksView()
            case .history: HistoryView()
            case .downloads: DownloadView()
            case .saveMedia:
                if let tab = browser.currentTab { SaveMediaSheet(tab: tab) }
            }
        }
        .sheet(item: pressedMediaBinding) { media in
            if let tab = browser.currentTab {
                ImageActionSheet(media: media, tab: tab)
            }
        }
        .sheet(item: $shareURL) { payload in
            ShareSheet(items: payload.urls) { shareURL = nil }
                .presentationDetents([.medium, .large])
        }
    }

    /// Long press on an image / GIF / video in the page.
    private var pressedMediaBinding: Binding<PressedMedia?> {
        Binding(
            get: { browser.currentTab?.pressedMedia },
            set: { browser.currentTab?.pressedMedia = $0 }
        )
    }

    // MARK: - Top bar

    private var topBar: some View {
        let tab = browser.currentTab
        return HStack(spacing: 8) {
            if !isEditing {
                navButton("chevron.backward", enabled: tab?.canGoBack == true, label: L10n.Browser.back) { tab?.webView.goBack() }
                navButton("chevron.forward", enabled: tab?.canGoForward == true, label: L10n.Browser.forward) { tab?.webView.goForward() }
            }
            addressField(tab)
            if isEditing {
                Button(L10n.Common.cancel) {
                    addressFocused = false
                    isEditing = false
                }
                .foregroundStyle(palette.textPrimary)
            } else {
                Button { tab?.takeSnapshot(); sheet = .tabs } label: {
                    Text(verbatim: "\(browser.tabs.count)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 24, height: 24)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.textPrimary, lineWidth: 1.6))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(L10n.Browser.tabs)
                menu(tab)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.background)
        .animation(.easeOut(duration: 0.2), value: isEditing)
    }

    private func addressField(_ tab: BrowserTab?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab?.isPrivate == true ? "eyeglasses" : (tab?.url?.scheme == "https" ? "lock.fill" : "magnifyingglass"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tab?.isPrivate == true ? palette.accentSoft : palette.textSecondary)
            TextField(L10n.Browser.addressPlaceholder, text: $address)
                .focused($addressFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .foregroundStyle(palette.textPrimary)
                .onSubmit {
                    browser.open(address, in: tab)
                    addressFocused = false
                    isEditing = false
                }
            if let tab, !tab.isBlank, !isEditing {
                Button {
                    if tab.isLoading {
                        tab.webView.stopLoading()
                    } else {
                        tab.webView.reload()
                    }
                } label: {
                    Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .accessibilityLabel(tab.isLoading ? L10n.Browser.stop : L10n.Browser.reload)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Capsule().fill(palette.surface))
        .onChange(of: addressFocused) { _, focused in
            isEditing = focused
            address = focused ? (tab?.url?.absoluteString ?? "") : (tab?.url?.host ?? "")
        }
        .onChange(of: tab?.url) { _, url in
            if !addressFocused { address = url?.host ?? "" }
        }
        .onAppear { address = tab?.url?.host ?? "" }
    }

    private func navButton(_ symbol: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32, height: 40)
        }
        .disabled(!enabled)
        .foregroundStyle(enabled ? palette.textPrimary : palette.textSecondary.opacity(0.5))
        .accessibilityLabel(label)
    }

    private func menu(_ tab: BrowserTab?) -> some View {
        Menu {
            if let tab, !tab.isBlank {
                Button { browser.addBookmark(for: tab) } label: { Label(L10n.Browser.addBookmark, systemImage: "bookmark") }
                Button { sheet = .saveMedia } label: { Label(L10n.Browser.saveMedia, systemImage: "arrow.down.to.line") }
                if let url = tab.url {
                    Button { shareURL = ExportPayload(urls: [url], mode: .share) } label: {
                        Label(L10n.Actions.share, systemImage: "square.and.arrow.up")
                    }
                }
                Button { browser.goHome(tab) } label: { Label(L10n.Browser.home, systemImage: "house") }
            }
            Divider()
            Button { sheet = .bookmarks } label: { Label(L10n.Browser.bookmarks, systemImage: "book") }
            Button { sheet = .history } label: { Label(L10n.Browser.history, systemImage: "clock") }
            Button { sheet = .downloads } label: { Label(L10n.Downloads.title, systemImage: "arrow.down.circle") }
            Divider()
            Button { browser.newTab() } label: { Label(L10n.Browser.newTab, systemImage: "plus.square.on.square") }
            Button { browser.newTab(isPrivate: true) } label: { Label(L10n.Browser.newPrivateTab, systemImage: "eyeglasses") }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 36, height: 40)
        }
        .accessibilityLabel(L10n.Library.options)
    }
}

/// Start page: search, quick access tiles, recent sites.
private struct StartPageView: View {
    let onOpen: (String) -> Void

    @Query(filter: #Predicate<Bookmark> { $0.isQuickAccess == true }, sort: \Bookmark.sortOrder) private var quick: [Bookmark]
    @Query(sort: \HistoryEntry.visitedAt, order: .reverse) private var history: [HistoryEntry]
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text(L10n.Tabs.browser)
                    .font(.largeTitle.weight(.bold))
                    .tracking(-0.6)
                    .foregroundStyle(palette.textPrimary)
                    .padding(.top, 12)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 18) {
                    ForEach(quick, id: \.id) { bookmark in
                        Button { onOpen(bookmark.urlString) } label: {
                            SiteTile(title: bookmark.title, urlString: bookmark.urlString)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L10n.Browser.recent)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .padding(.bottom, 8)
                        ForEach(history.prefix(6), id: \.id) { entry in
                            Button { onOpen(entry.urlString) } label: {
                                HStack(spacing: 12) {
                                    SiteIcon(urlString: entry.urlString, size: 32)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.title.isEmpty ? entry.urlString : entry.title)
                                            .font(.subheadline)
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        Text(URL(string: entry.urlString)?.host ?? "")
                                            .font(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, TabBarMetrics.contentInset + 20)
        }
    }
}

/// Site icon: the site's own touch icon, or a lettered tile. Loaded only from the site itself.
struct SiteIcon: View {
    let urlString: String
    var size: CGFloat = 56
    @Environment(\.vaultPalette) private var palette

    private var host: String { URL(string: urlString)?.host ?? urlString }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(palette.surface)
            Text(String(host.replacingOccurrences(of: "www.", with: "").prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(palette.accentSoft)
            if let scheme = URL(string: urlString)?.scheme, let iconURL = URL(string: "\(scheme)://\(host)/apple-touch-icon.png") {
                AsyncImage(url: iconURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            }
        }
        .frame(width: size, height: size)
    }
}

private struct SiteTile: View {
    let title: String
    let urlString: String
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        VStack(spacing: 6) {
            SiteIcon(urlString: urlString)
            Text(title)
                .font(.caption)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
    }
}
