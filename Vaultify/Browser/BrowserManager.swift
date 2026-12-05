import Foundation
import WebKit
import SwiftData
import Observation

enum SearchEngine: String, CaseIterable, Identifiable {
    case google, duckDuckGo, bing
    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        }
    }

    func url(for query: String) -> URL? {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch self {
        case .google: return URL(string: "https://www.google.com/search?q=\(encoded)")
        case .duckDuckGo: return URL(string: "https://duckduckgo.com/?q=\(encoded)")
        case .bing: return URL(string: "https://www.bing.com/search?q=\(encoded)")
        }
    }
}

/// Tabs, navigation, history, bookmarks and browser data. Lives as long as the app.
@MainActor
@Observable
final class BrowserManager {
    private enum Keys {
        static let engine = "vaultify.browser.engine"
        static let homepage = "vaultify.browser.homepage"
        static let saveHistory = "vaultify.browser.saveHistory"
        static let seeded = "vaultify.browser.seeded"
    }

    static let maxTabs = 20

    private(set) var tabs: [BrowserTab] = []
    var currentTabID: UUID?

    var searchEngine: SearchEngine = .google {
        didSet { UserDefaults.standard.set(searchEngine.rawValue, forKey: Keys.engine) }
    }
    /// Empty = Vaultify start page.
    var homepage: String = "" {
        didSet { UserDefaults.standard.set(homepage, forKey: Keys.homepage) }
    }
    var saveHistory: Bool = true {
        didSet { UserDefaults.standard.set(saveHistory, forKey: Keys.saveHistory) }
    }

    private let repository: MediaRepository
    private let downloads: DownloadManager
    private let toasts: ToastCenter
    @ObservationIgnored private var delegate: BrowserNavigationDelegate!
    @ObservationIgnored private var userAgent: String?

    init(repository: MediaRepository, downloads: DownloadManager, toasts: ToastCenter) {
        self.repository = repository
        self.downloads = downloads
        self.toasts = toasts
        let defaults = UserDefaults.standard
        searchEngine = defaults.string(forKey: Keys.engine).flatMap(SearchEngine.init(rawValue:)) ?? .google
        homepage = defaults.string(forKey: Keys.homepage) ?? ""
        saveHistory = defaults.object(forKey: Keys.saveHistory) as? Bool ?? true
        delegate = BrowserNavigationDelegate(manager: self)
    }

    var currentTab: BrowserTab? {
        tabs.first { $0.id == currentTabID } ?? tabs.last
    }

    // MARK: - Tabs

    @discardableResult
    func newTab(isPrivate: Bool = false, url: URL? = nil) -> BrowserTab {
        if tabs.count >= Self.maxTabs, let oldest = tabs.first {
            close(oldest)
        }
        let tab = BrowserTab(isPrivate: isPrivate || repository.security.privateViewing)
        tab.webView.navigationDelegate = delegate
        tab.webView.uiDelegate = delegate
        tabs.append(tab)
        currentTabID = tab.id
        if let url {
            tab.load(url)
        } else if !homepage.isEmpty, let home = Self.url(from: homepage) {
            tab.load(home)
        }
        return tab
    }

    func select(_ tab: BrowserTab) {
        currentTab?.takeSnapshot()
        currentTabID = tab.id
    }

    func close(_ tab: BrowserTab) {
        tab.webView.stopLoading()
        tab.webView.configuration.userContentController.removeScriptMessageHandler(forName: ImageLongPress.handlerName)
        tab.webView.navigationDelegate = nil
        tab.webView.uiDelegate = nil
        tabs.removeAll { $0.id == tab.id }
        if currentTabID == tab.id { currentTabID = tabs.last?.id }
    }

    func closeAllPrivateTabs() {
        tabs.filter(\.isPrivate).forEach(close)
    }

    /// Makes sure there is a tab to show.
    func ensureTab() {
        if tabs.isEmpty { newTab() }
    }

    // MARK: - Navigation

    /// Opens a URL or searches with the chosen engine.
    func open(_ input: String, in tab: BrowserTab? = nil) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let target = tab ?? currentTab ?? newTab()
        if let url = Self.url(from: text) {
            target.load(url)
        } else if let url = searchEngine.url(for: text) {
            target.load(url)
        }
    }

    func goHome(_ tab: BrowserTab) {
        if !homepage.isEmpty, let home = Self.url(from: homepage) {
            tab.load(home)
        } else {
            tab.webView.stopLoading()
            tab.url = nil
            tab.title = ""
        }
    }

    static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" ") else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            return url
        }
        if trimmed.contains("."), !trimmed.hasSuffix("."), let url = URL(string: "https://" + trimmed), url.host != nil {
            return url
        }
        return nil
    }

    // MARK: - History & bookmarks

    func recordVisit(_ tab: BrowserTab) {
        guard saveHistory, !tab.isPrivate, let url = tab.url, ["http", "https"].contains(url.scheme ?? "") else { return }
        var descriptor = FetchDescriptor<HistoryEntry>(sortBy: [SortDescriptor(\.visitedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        if let last = try? repository.context.fetch(descriptor).first, last.urlString == url.absoluteString {
            last.visitedAt = Date()
            last.title = tab.displayTitle
        } else {
            repository.context.insert(HistoryEntry(urlString: url.absoluteString, title: tab.displayTitle))
        }
        repository.save()
    }

    func addBookmark(for tab: BrowserTab) {
        guard let url = tab.url else { return }
        let urlString = url.absoluteString
        let descriptor = FetchDescriptor<Bookmark>(predicate: #Predicate { $0.urlString == urlString })
        if (try? repository.context.fetchCount(descriptor)) ?? 0 > 0 {
            toasts.show(L10n.Browser.alreadyBookmarked, style: .info)
            return
        }
        repository.context.insert(Bookmark(title: tab.displayTitle, urlString: urlString))
        repository.save()
        toasts.show(L10n.Browser.bookmarkAdded)
    }

    /// Quick-access defaults from the brief, added once. The user can remove or add any site.
    func seedQuickBookmarksIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Keys.seeded) else { return }
        let defaults: [(String, String)] = [
            ("Google", "https://www.google.com"),
            ("YouTube", "https://m.youtube.com"),
            ("Telegram", "https://web.telegram.org"),
            ("Reddit", "https://www.reddit.com")
        ]
        for (index, entry) in defaults.enumerated() {
            repository.context.insert(Bookmark(title: entry.0, urlString: entry.1, isQuickAccess: true, sortOrder: index))
        }
        repository.save()
        UserDefaults.standard.set(true, forKey: Keys.seeded)
    }

    // MARK: - Data

    func clearHistory() {
        try? repository.context.delete(model: HistoryEntry.self)
        repository.save()
    }

    func clearCookies() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: [WKWebsiteDataTypeCookies, WKWebsiteDataTypeLocalStorage,
                                         WKWebsiteDataTypeSessionStorage, WKWebsiteDataTypeIndexedDBDatabases],
                               modifiedSince: .distantPast)
    }

    func clearCache() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
                                         WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeOfflineWebApplicationCache],
                               modifiedSince: .distantPast)
    }

    // MARK: - Downloads

    /// Headers so the server sees the same browser session: cookies of this tab, referer, user agent.
    func requestHeaders(for url: URL, from tab: BrowserTab) async -> [String: String] {
        let cookies = await tab.webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let host = url.host?.lowercased() ?? ""
        let matching = cookies.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return host == domain || host.hasSuffix("." + domain)
        }
        var headers = HTTPCookie.requestHeaderFields(with: matching)
        if let referer = tab.url?.absoluteString { headers["Referer"] = referer }
        if userAgent == nil {
            userAgent = try? await tab.webView.evaluateJavaScript("navigator.userAgent") as? String
        }
        if let userAgent { headers["User-Agent"] = userAgent }
        return headers
    }

    func download(_ url: URL, suggestedName: String?, from tab: BrowserTab, folderID: UUID?, favorite: Bool) async {
        let headers = await requestHeaders(for: url, from: tab)
        downloads.enqueue(url: url, suggestedName: suggestedName, folderID: folderID, favorite: favorite, headers: headers)
    }

    fileprivate func tab(for webView: WKWebView) -> BrowserTab? {
        tabs.first { $0.webView === webView }
    }
}

/// Navigation and UI delegate shared by all tabs.
@MainActor
final class BrowserNavigationDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var manager: BrowserManager?

    init(manager: BrowserManager) {
        self.manager = manager
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let manager, let tab = manager.tab(for: webView) else { return }
        manager.recordVisit(tab)
    }

    /// Responses the browser cannot display (files) become downloads into the vault.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard !navigationResponse.canShowMIMEType,
              navigationResponse.isForMainFrame,
              let url = navigationResponse.response.url,
              let manager, let tab = manager.tab(for: webView) else {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        let name = navigationResponse.response.suggestedFilename
        Task { await manager.download(url, suggestedName: name, from: tab, folderID: nil, favorite: false) }
    }

    /// `target="_blank"` links open in the same tab.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
