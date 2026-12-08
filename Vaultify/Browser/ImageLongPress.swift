import SwiftUI
import WebKit
import SwiftData

/// What the user long-pressed on a page: an image, GIF or video, plus the link around it.
struct PressedMedia: Identifiable, Equatable {
    enum Kind: String { case image, gif, video }

    let id = UUID()
    let source: String
    let kind: Kind
    let link: URL?
    let width: Int
    let height: Int

    var url: URL? { URL(string: source) }
    var scheme: String { url?.scheme?.lowercased() ?? "" }
    var isWeb: Bool { scheme == "http" || scheme == "https" }
    var isData: Bool { scheme == "data" }
    var isBlob: Bool { scheme == "blob" }

    /// Video blobs are MediaSource streams (often DRM) — not saved, by design.
    var isSavable: Bool {
        switch kind {
        case .video: return isWeb && !["m3u8", "mpd"].contains(url?.pathExtension.lowercased() ?? "")
        case .image, .gif: return isWeb || isData || isBlob
        }
    }

    /// A name only when the URL already has a real file extension; otherwise the download decides.
    var suggestedName: String? {
        guard let url, isWeb else { return nil }
        let name = url.lastPathComponent
        return (name as NSString).pathExtension.isEmpty ? nil : name
    }
}

/// In-page long-press detection for the Vaultify browser. The page's own image callout is turned off
/// for images so Vaultify's menu can offer "Save to vault". It only reads what the page shows.
enum ImageLongPress {
    static let handlerName = "vaultifyLongPress"

    static let script = #"""
    (function () {
      if (window.__vaultifyLongPress) return; window.__vaultifyLongPress = true;
      var style = document.createElement('style');
      style.textContent = 'img, video { -webkit-touch-callout: none !important; -webkit-user-select: none !important; }';
      (document.head || document.documentElement).appendChild(style);
      var timer = null, startX = 0, startY = 0, suppressClickUntil = 0;
      // Lifting the finger after a long press must not also follow the link around the image.
      document.addEventListener('click', function (e) {
        if (Date.now() < suppressClickUntil) { e.preventDefault(); e.stopPropagation(); }
      }, true);
      function abs(u) { try { return new URL(u, document.baseURI).href; } catch (e) { return null; } }
      function backgroundURL(el) {
        var bg = getComputedStyle(el).backgroundImage;
        var m = bg && bg.match(/url\(["']?([^"')]+)["']?\)/);
        return m ? abs(m[1]) : null;
      }
      function find(x, y) {
        var els = document.elementsFromPoint(x, y);
        for (var i = 0; i < els.length && i < 12; i++) {
          var el = els[i];
          if (el.tagName === 'IMG' && (el.currentSrc || el.src)) {
            return { src: abs(el.currentSrc || el.src), kind: 'image', w: el.naturalWidth, h: el.naturalHeight, el: el };
          }
          if (el.tagName === 'VIDEO') {
            var s = el.currentSrc || el.src;
            if (!s) { var so = el.querySelector('source'); if (so) s = so.src; }
            if (s) return { src: abs(s), kind: 'video', w: el.videoWidth, h: el.videoHeight, el: el };
          }
          var bg = backgroundURL(el);
          if (bg) return { src: bg, kind: 'image', w: el.clientWidth, h: el.clientHeight, el: el };
        }
        return null;
      }
      function cancel() { if (timer) { clearTimeout(timer); timer = null; } }
      document.addEventListener('touchstart', function (e) {
        cancel();
        if (e.touches.length !== 1) return;
        var t = e.touches[0]; startX = t.clientX; startY = t.clientY;
        timer = setTimeout(function () {
          timer = null;
          var hit = find(startX, startY);
          if (!hit || !hit.src) return;
          suppressClickUntil = Date.now() + 1000;
          var link = hit.el.closest ? hit.el.closest('a[href]') : null;
          var kind = hit.kind;
          if (kind === 'image' && /^data:image\/gif|\.gif(\?|#|$)/i.test(hit.src)) kind = 'gif';
          window.webkit.messageHandlers.vaultifyLongPress.postMessage({
            src: hit.src, kind: kind, link: link ? link.href : null, width: hit.w || 0, height: hit.h || 0
          });
        }, 550);
      }, { passive: true, capture: true });
      document.addEventListener('touchmove', function (e) {
        if (!timer || e.touches.length !== 1) return cancel();
        var t = e.touches[0];
        if (Math.abs(t.clientX - startX) > 10 || Math.abs(t.clientY - startY) > 10) cancel();
      }, { passive: true, capture: true });
      document.addEventListener('touchend', cancel, { passive: true, capture: true });
      document.addEventListener('touchcancel', cancel, { passive: true, capture: true });
      window.addEventListener('scroll', cancel, { passive: true, capture: true });
    })();
    """#

    /// Reads a `blob:` image through the page (it is already loaded there) as a data URL. 50 MB cap.
    static let blobReader = """
    const response = await fetch(src);
    const blob = await response.blob();
    if (blob.size > 50 * 1024 * 1024) { return null; }
    return await new Promise(function (resolve) {
      const reader = new FileReader();
      reader.onload = function () { resolve(reader.result); };
      reader.onerror = function () { resolve(null); };
      reader.readAsDataURL(blob);
    });
    """

    static func install(in controller: WKUserContentController, bridge: LongPressBridge) {
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        controller.add(bridge, name: handlerName)
    }

    /// `data:image/...;base64,...` → bytes and a file extension.
    static func decodeDataURL(_ string: String) -> (data: Data, ext: String)? {
        guard string.hasPrefix("data:"), let comma = string.firstIndex(of: ",") else { return nil }
        let meta = string[string.index(string.startIndex, offsetBy: 5)..<comma]
        guard meta.hasSuffix(";base64") else { return nil }
        let mime = meta.split(separator: ";").first.map(String.init) ?? "image/jpeg"
        guard let data = Data(base64Encoded: String(string[string.index(after: comma)...]), options: .ignoreUnknownCharacters),
              !data.isEmpty else { return nil }
        let ext: String
        switch mime.lowercased() {
        case "image/gif": ext = "gif"
        case "image/png": ext = "png"
        case "image/webp": ext = "webp"
        case "image/heic": ext = "heic"
        default: ext = "jpg"
        }
        return (data, ext)
    }
}

/// Receives the page's long-press messages for one tab. Holds the tab weakly (no retain cycle).
@MainActor
final class LongPressBridge: NSObject, WKScriptMessageHandler {
    weak var tab: BrowserTab?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == ImageLongPress.handlerName,
              let body = message.body as? [String: Any],
              let source = body["src"] as? String, !source.isEmpty,
              let tab else { return }
        let kind = PressedMedia.Kind(rawValue: body["kind"] as? String ?? "") ?? .image
        let link = (body["link"] as? String).flatMap(URL.init(string:))
        let width = (body["width"] as? NSNumber)?.intValue ?? 0
        let height = (body["height"] as? NSNumber)?.intValue ?? 0
        Haptics.impact()
        tab.pressedMedia = PressedMedia(source: source, kind: kind, link: link, width: width, height: height)
    }
}

/// Vaultify's long-press menu: save to the vault (default folder or a chosen one), open, copy link.
struct ImageActionSheet: View {
    let media: PressedMedia
    let tab: BrowserTab

    @Environment(BrowserManager.self) private var browser
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Folder.name) private var folders: [Folder]

    @State private var showFolderPicker = false
    @State private var favorite = false
    @State private var isSaving = false

    private var defaultFolderName: String {
        let id = services?.downloads.defaultFolderID
        return folders.first { $0.id == id }?.name ?? L10n.Folders.noFolder
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            if media.isSavable {
                Button {
                    save(to: services?.downloads.defaultFolderID)
                } label: {
                    Label(L10n.Browser.saveToVault, systemImage: "lock.square.stack")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.vaultPrimary)
                .disabled(isSaving)

                HStack(spacing: 10) {
                    Button {
                        showFolderPicker = true
                    } label: {
                        Label(L10n.Browser.saveToFolder, systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.vaultSecondary)
                    Button {
                        Haptics.selection()
                        favorite.toggle()
                    } label: {
                        Image(systemName: favorite ? "heart.fill" : "heart")
                            .foregroundStyle(favorite ? VaultPalette.danger : palette.textPrimary)
                            .frame(width: 24)
                    }
                    .buttonStyle(.vaultSecondary)
                    .frame(width: 64)
                    .accessibilityLabel(L10n.Library.filterFavorites)
                    .accessibilityAddTraits(favorite ? .isSelected : [])
                }
                Text(L10n.Browser.defaultFolder(defaultFolderName))
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            } else {
                Text(L10n.Browser.protectedNotSupported)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                if media.isWeb, let url = media.url {
                    row(media.kind == .video ? L10n.Browser.openVideo : L10n.Browser.openImage, "arrow.up.right.square") {
                        tab.load(url)
                        dismiss()
                    }
                }
                if let link = media.link {
                    row(L10n.Browser.openLinkNewTab, "plus.square.on.square") {
                        browser.newTab(isPrivate: tab.isPrivate, url: link)
                        dismiss()
                    }
                }
                if media.isWeb {
                    row(L10n.Browser.copyImageLink, "link") {
                        UIPasteboard.general.string = media.source
                        services?.toasts.show(L10n.Browser.linkCopied, style: .info)
                        dismiss()
                    }
                }
            }
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.background)
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerSheet(title: L10n.Downloads.saveTo, excluding: nil) { folder in
                save(to: folder?.id)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            preview
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(kindTitle)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            palette.surfaceElevated
            if media.kind != .video {
                if media.isData, let decoded = ImageLongPress.decodeDataURL(media.source), let image = UIImage(data: decoded.data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if media.isWeb, let url = media.url {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                }
            }
            if media.kind == .video {
                Image(systemName: "play.fill").foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var kindTitle: String {
        switch media.kind {
        case .image: return L10n.Browser.pressedImage
        case .gif: return L10n.Browser.pressedGIF
        case .video: return L10n.Browser.pressedVideo
        }
    }

    private var detail: String {
        var parts: [String] = []
        if media.width > 0 && media.height > 0 { parts.append("\(media.width)×\(media.height)") }
        if media.isWeb, let host = media.url?.host { parts.append(host) }
        return parts.joined(separator: " · ")
    }

    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(palette.accentSoft)
                    .frame(width: 24)
                Text(title)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func save(to folderID: UUID?) {
        guard let services, !isSaving else { return }
        isSaving = true
        let media = self.media
        let tab = self.tab
        let markFavorite = favorite
        Task {
            if media.isWeb, let url = media.url {
                await browser.download(url, suggestedName: media.suggestedName, from: tab, folderID: folderID, favorite: markFavorite)
            } else {
                await saveInline(media, folderID: folderID, favorite: markFavorite, services: services)
            }
            isSaving = false
            dismiss()
        }
    }

    /// data: and blob: images are already in the page; they are written to a temporary file and imported.
    private func saveInline(_ media: PressedMedia, folderID: UUID?, favorite: Bool, services: Services) async {
        var dataURL = media.source
        if media.isBlob {
            let result = try? await tab.webView.callAsyncJavaScript(
                ImageLongPress.blobReader, arguments: ["src": media.source], in: nil, contentWorld: .page
            )
            guard let string = result as? String else {
                services.toasts.show(L10n.Browser.protectedNotSupported, style: .error)
                return
            }
            dataURL = string
        }
        guard let decoded = ImageLongPress.decodeDataURL(dataURL) else {
            services.toasts.show(L10n.Browser.protectedNotSupported, style: .error)
            return
        }
        let file = services.storage.newTemporaryURL(extension: media.kind == .gif ? "gif" : decoded.ext)
        do {
            try decoded.data.write(to: file, options: .atomic)
        } catch {
            services.toasts.error(error)
            return
        }
        let folder = folderID.flatMap { id in folders.first { $0.id == id } }
        let items = await services.importer.importFiles([file], into: folder, deleteSourceAfter: true)
        if favorite, !items.isEmpty {
            items.forEach { $0.isFavorite = true }
            services.repository.save()
        }
    }
}
