import SwiftUI

/// Decrypts and shows an item's thumbnail; falls back to a type icon.
struct MediaThumbnail: View {
    let item: MediaItem
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            palette.surfaceElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .clipped()
        .task(id: item.thumbnailPath) {
            guard let path = item.thumbnailPath, let services else { return }
            if let cached = services.thumbnails.cachedImage(path: path) {
                image = cached
                return
            }
            guard let key = services.security.masterKey else { return }
            let loaded = await services.thumbnails.image(path: path, masterKey: key)
            // No animation: hundreds of cells fading in while scrolling caused stutter.
            if !Task.isCancelled { image = loaded }
        }
    }

    private var placeholderSymbol: String {
        switch item.kind {
        case .photo: return "photo"
        case .gif: return "photo.stack"
        case .video: return "film"
        case .document: return "doc"
        }
    }
}
