import UIKit
import WebKit
import Observation

/// One browser tab with its own WKWebView. Private tabs use a non-persistent data store.
@MainActor
@Observable
final class BrowserTab: Identifiable {
    let id = UUID()
    let isPrivate: Bool
    let webView: WKWebView

    var title = ""
    var url: URL?
    var progress: Double = 0
    var isLoading = false
    var canGoBack = false
    var canGoForward = false
    var snapshot: UIImage?
    /// Set by a long press on an image / GIF / video in the page; shows Vaultify's save menu.
    var pressedMedia: PressedMedia?

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    private let bridge: LongPressBridge

    init(isPrivate: Bool) {
        self.isPrivate = isPrivate
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.websiteDataStore = isPrivate ? .nonPersistent() : .default()
        let bridge = LongPressBridge()
        ImageLongPress.install(in: configuration.userContentController, bridge: bridge)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        self.webView = webView
        self.bridge = bridge
        bridge.tab = self
        observe()
    }

    var isBlank: Bool { url == nil }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return url?.host ?? ""
    }

    func load(_ url: URL) {
        self.url = url
        webView.load(URLRequest(url: url))
    }

    func takeSnapshot() {
        guard !isBlank else { snapshot = nil; return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 360
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            MainActor.assumeIsolated {
                self?.snapshot = image
            }
        }
    }

    private func observe() {
        observations = [
            webView.observe(\.title) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.title = view.title ?? "" }
            },
            webView.observe(\.url) { [weak self] view, _ in
                MainActor.assumeIsolated { if let url = view.url { self?.url = url } }
            },
            webView.observe(\.estimatedProgress) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.progress = view.estimatedProgress }
            },
            webView.observe(\.isLoading) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.isLoading = view.isLoading }
            },
            webView.observe(\.canGoBack) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoForward = view.canGoForward }
            }
        ]
    }
}
