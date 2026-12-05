import Foundation
import WebKit

/// A media file found on the open page.
struct FoundMedia: Identifiable, Hashable {
    enum Kind: String { case image, video }
    enum Support: Hashable {
        case downloadable
        case stream      // HLS/DASH playlists
        case protectedOrBlob  // blob:, MediaSource, DRM
    }

    let id = UUID()
    let url: URL
    let kind: Kind
    let width: Int
    let height: Int
    let poster: URL?

    var support: Support {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return .protectedOrBlob }
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "mpd" { return .stream }
        return .downloadable
    }

    var fileName: String {
        let name = url.lastPathComponent
        if !name.isEmpty, !(name as NSString).pathExtension.isEmpty { return name }
        return (name.isEmpty ? "media" : name) + (kind == .video ? ".mp4" : ".jpg")
    }
}

/// Collects images (≥ 200 px), <video> sources, Open Graph media and direct media links from the page.
/// It only reads what the page already exposes; it does not bypass DRM, sign-ins or protections.
enum MediaSniffer {
    private static let script = #"""
    (function () {
      const out = []; const seen = new Set();
      function abs(u) { try { return new URL(u, document.baseURI).href; } catch (e) { return null; } }
      function add(u, kind, w, h, poster) {
        u = abs(u); if (!u || seen.has(u)) return; seen.add(u);
        out.push({ url: u, kind: kind, width: w || 0, height: h || 0, poster: poster ? abs(poster) : null });
      }
      document.querySelectorAll('video').forEach(function (v) {
        const src = v.currentSrc || v.src;
        if (src) add(src, 'video', v.videoWidth, v.videoHeight, v.poster);
        v.querySelectorAll('source').forEach(function (s) { add(s.src, 'video', v.videoWidth, v.videoHeight, v.poster); });
      });
      document.querySelectorAll('img').forEach(function (i) {
        if (i.naturalWidth >= 200 && i.naturalHeight >= 200) add(i.currentSrc || i.src, 'image', i.naturalWidth, i.naturalHeight, null);
      });
      document.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"],meta[property="og:video:secure_url"]')
        .forEach(function (m) { add(m.content, 'video', 0, 0, null); });
      document.querySelectorAll('meta[property="og:image"]').forEach(function (m) { add(m.content, 'image', 0, 0, null); });
      document.querySelectorAll('a[href]').forEach(function (a) {
        const h = a.href.toLowerCase().split('?')[0];
        if (/\.(mp4|mov|m4v|webm)$/.test(h)) add(a.href, 'video');
        else if (/\.(jpe?g|png|gif|webp|heic)$/.test(h)) add(a.href, 'image');
      });
      return JSON.stringify(out.slice(0, 200));
    })();
    """#

    private struct Raw: Decodable {
        let url: String
        let kind: String
        let width: Double?
        let height: Double?
        let poster: String?
    }

    @MainActor
    static func scan(_ webView: WKWebView) async -> [FoundMedia] {
        guard let json = try? await webView.evaluateJavaScript(script) as? String,
              let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode([Raw].self, from: data) else { return [] }
        return raw.compactMap { item in
            guard let url = URL(string: item.url) else { return nil }
            return FoundMedia(
                url: url,
                kind: item.kind == "video" ? .video : .image,
                width: Int(item.width ?? 0),
                height: Int(item.height ?? 0),
                poster: item.poster.flatMap(URL.init(string:))
            )
        }
        .sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind == .video }
            return lhs.width * lhs.height > rhs.width * rhs.height
        }
    }
}
