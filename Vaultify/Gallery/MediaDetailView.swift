import SwiftUI
import SwiftData
import QuickLook

/// Full-screen viewer: swipe between items, pinch/double-tap zoom, swipe down to close.
struct MediaDetailView: View {
    let itemIDs: [UUID]

    @Query private var allItems: [MediaItem]
    @Environment(\.services) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var currentID: UUID
    @State private var chromeVisible = true
    @State private var isZoomed = false
    @State private var dragOffset: CGFloat = 0
    @State private var showInfo = false
    @State private var showFolderPicker = false
    @State private var showCategoryPicker = false
    @State private var confirmTrash = false
    @State private var exportPayload: ExportPayload?
    @State private var isWorking = false

    init(itemIDs: [UUID], startID: UUID) {
        self.itemIDs = itemIDs
        _currentID = State(initialValue: startID)
    }

    private var items: [MediaItem] {
        let byID = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return itemIDs.compactMap { byID[$0] }
    }

    private var current: MediaItem? {
        items.first { $0.id == currentID }
    }

    var body: some View {
        let list = items
        ZStack {
            Color.black
                .opacity(1 - min(0.6, Double(dragOffset / 600)))
                .ignoresSafeArea()

            TabView(selection: $currentID) {
                ForEach(list, id: \.id) { item in
                    MediaPage(item: item, isCurrent: item.id == currentID, isZoomed: $isZoomed, onPlay: { video in
                        let queue = list
                        dismiss()
                        services?.player.play(video, queue: queue)
                    }) {
                        withAnimation(.easeOut(duration: 0.2)) { chromeVisible.toggle() }
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .offset(y: dragOffset)
            .simultaneousGesture(dismissGesture)

            if chromeVisible, let item = current {
                VStack(spacing: 0) {
                    topBar(item)
                    Spacer()
                    bottomBar(item)
                }
                .transition(.opacity)
            }

            if isWorking {
                ProgressView().controlSize(.large).tint(.white)
            }
        }
        .statusBarHidden(!chromeVisible)
        .preferredColorScheme(.dark)
        .onChange(of: list.map(\.id)) { _, ids in
            if ids.isEmpty { dismiss() }
            else if !ids.contains(currentID) { currentID = ids[0] }
        }
        .sheet(isPresented: $showInfo) {
            if let item = current { MediaInfoSheet(item: item) }
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerSheet(title: L10n.Actions.moveTo, excluding: nil) { folder in
                if let item = current {
                    services?.repository.move([item], to: folder)
                    services?.toasts.show(L10n.Actions.moved(1))
                }
            }
        }
        .sheet(isPresented: $showCategoryPicker) {
            if let item = current { CategoryPickerSheet(items: [item]) }
        }
        .sheet(item: $exportPayload, onDismiss: cleanupExport) { payload in
            switch payload.mode {
            case .share:
                ShareSheet(items: payload.urls) { exportPayload = nil }
            case .files:
                DocumentExportPicker(urls: payload.urls) { saved in
                    if saved { services?.toasts.show(L10n.Actions.savedToFiles) }
                    exportPayload = nil
                }
            }
        }
        .confirmationDialog(L10n.Actions.trashConfirm(1), isPresented: $confirmTrash, titleVisibility: .visible) {
            Button(L10n.Actions.moveToTrash, role: .destructive) {
                if let item = current { services?.repository.trash([item]) }
            }
        }
    }

    // MARK: - Chrome

    private func topBar(_ item: MediaItem) -> some View {
        HStack(spacing: 12) {
            circleButton("xmark", label: L10n.Common.cancel) { dismiss() }
            VStack(spacing: 1) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(Formatters.date(item.createdAt, locale: locale))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            circleButton("info.circle", label: L10n.Viewer.info) { showInfo = true }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func bottomBar(_ item: MediaItem) -> some View {
        HStack {
            barButton("square.and.arrow.up", L10n.Actions.share) { Task { await export(item, toFiles: false) } }
            barButton(item.isFavorite ? "heart.fill" : "heart", item.isFavorite ? L10n.Actions.unfavorite : L10n.Actions.favorite) {
                services?.repository.toggleFavorite([item])
                Haptics.selection()
            }
            barButton("folder", L10n.Actions.move) { showFolderPicker = true }
            Menu {
                Button { services?.repository.setHidden([item], hidden: !item.isHidden) } label: {
                    Label(item.isHidden ? L10n.Actions.unhide : L10n.Actions.hide, systemImage: item.isHidden ? "eye" : "eye.slash")
                }
                Button { showCategoryPicker = true } label: { Label(L10n.Actions.category, systemImage: "tag") }
                if item.kind != .document {
                    Button { Task { await saveToPhotos(item) } } label: {
                        Label(L10n.Actions.saveToPhotos, systemImage: "photo.on.rectangle.angled")
                    }
                }
                Button { Task { await export(item, toFiles: true) } } label: {
                    Label(L10n.Actions.saveToFiles, systemImage: "folder.badge.plus")
                }
            } label: {
                barLabel("ellipsis.circle", L10n.Actions.more)
            }
            barButton("trash", L10n.Actions.delete) { confirmTrash = true }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .accessibilityLabel(label)
    }

    private func barButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { barLabel(symbol, title) }
    }

    private func barLabel(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium))
            Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 48)
    }

    // MARK: - Gestures

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard !isZoomed, value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dragOffset = value.translation.height
            }
            .onEnded { _ in
                if dragOffset > 140 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { dragOffset = 0 }
                }
            }
    }

    // MARK: - Actions

    private func export(_ item: MediaItem, toFiles: Bool) async {
        guard let services else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let urls = try await services.exporter.decryptToTemporary([item])
            exportPayload = ExportPayload(urls: urls, mode: toFiles ? .files : .share)
        } catch {
            services.toasts.error(error)
        }
    }

    private func saveToPhotos(_ item: MediaItem) async {
        guard let services else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let count = try await services.exporter.saveToPhotos([item])
            services.toasts.show(L10n.Actions.savedToPhotos(count))
        } catch {
            services.toasts.error(error)
        }
    }

    private func cleanupExport() {
        if let urls = exportPayload?.urls { services?.exporter.cleanup(urls) }
        services?.storage.clearTemporaryExports()
    }
}

// MARK: - Page

/// One page of the viewer. Loads only while near the screen; videos pause when swiped away.
private struct MediaPage: View {
    let item: MediaItem
    let isCurrent: Bool
    @Binding var isZoomed: Bool
    let onPlay: (MediaItem) -> Void
    let onTap: () -> Void

    var body: some View {
        Group {
            switch item.kind {
            case .photo, .gif:
                PhotoPage(item: item, isCurrent: isCurrent, isZoomed: $isZoomed, onTap: onTap)
            case .video:
                VideoPage(item: item, onPlay: onPlay)
                    .onTapGesture(perform: onTap)
            case .document:
                DocumentPage(item: item)
                    .onTapGesture(perform: onTap)
            }
        }
    }
}

/// Wrapper to move a decoded image across actors.
private struct DecodedImage: @unchecked Sendable {
    let image: UIImage
    let animated: Bool
}

private struct PhotoPage: View {
    let item: MediaItem
    let isCurrent: Bool
    @Binding var isZoomed: Bool
    let onTap: () -> Void

    @Environment(\.services) private var services
    @State private var decoded: DecodedImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let decoded {
                ZoomableImageView(image: decoded.image, isZoomed: $isZoomed, onSingleTap: onTap)
            } else if failed {
                Label(L10n.Errors.fileCorrupted, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                MediaThumbnail(item: item)
                    .scaledToFit()
                    .overlay(ProgressView().tint(.white))
            }
        }
        .task(id: item.id) { await load() }
    }

    private func load() async {
        guard decoded == nil, let services, let key = services.security.masterKey else { return }
        let url = services.repository.fileURL(for: item)
        let isGIF = item.kind == .gif
        let maxPixel = Int(UIScreen.main.nativeBounds.height * 1.5)
        let result = await Task.detached(priority: .userInitiated) { () -> DecodedImage? in
            guard let reader = try? EncryptedFileReader(url: url, masterKey: key),
                  let data = try? reader.readAll(),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            if isGIF, let animated = ImageDecoding.animatedImage(source) {
                return DecodedImage(image: animated, animated: true)
            }
            guard let image = ImageDecoding.downsample(source, maxPixel: maxPixel) else { return nil }
            return DecodedImage(image: image, animated: false)
        }.value
        if let result {
            decoded = result
        } else {
            failed = true
        }
    }
}

enum ImageDecoding {
    static func downsample(_ source: CGImageSource, maxPixel: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Builds an animated UIImage from GIF frames (frame delays from the file, capped at 300 frames).
    static func animatedImage(_ source: CGImageSource) -> UIImage? {
        let count = min(CGImageSourceGetCount(source), 300)
        guard count > 1 else { return nil }
        var frames: [UIImage] = []
        var duration: Double = 0
        for index in 0..<count {
            guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: frame))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            duration += delay < 0.02 ? 0.1 : delay
        }
        return UIImage.animatedImage(with: frames, duration: duration)
    }
}

/// UIScrollView-based zoom: pinch, double-tap to zoom in/out, single tap toggles the chrome.
private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    @Binding var isZoomed: Bool
    let onSingleTap: () -> Void

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 5
        scroll.minimumZoomScale = 1
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            imageView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor)
        ])
        context.coordinator.imageView = imageView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap))
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomableImageView
        weak var imageView: UIImageView?

        init(parent: ZoomableImageView) { self.parent = parent }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let zoomed = scrollView.zoomScale > 1.01
            if parent.isZoomed != zoomed { parent.isZoomed = zoomed }
        }

        @objc func doubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scroll = recognizer.view as? UIScrollView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = recognizer.location(in: imageView)
                let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
                scroll.zoom(to: CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), size: size), animated: true)
            }
        }

        @objc func singleTap() {
            parent.onSingleTap()
        }
    }
}

/// Video page: poster with a play button; playback happens in the full player.
private struct VideoPage: View {
    let item: MediaItem
    let onPlay: (MediaItem) -> Void

    var body: some View {
        ZStack {
            MediaThumbnail(item: item)
                .aspectRatio(CGFloat(max(item.width, 1)) / CGFloat(max(item.height, 1)), contentMode: .fit)
            Button { onPlay(item) } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(.black.opacity(0.45)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            }
            .accessibilityLabel(L10n.Player.play)
            VStack {
                Spacer()
                if item.playbackPosition > 2 {
                    Text(L10n.Player.resumeAt(Formatters.duration(item.playbackPosition)))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black.opacity(0.5)))
                        .padding(.bottom, 120)
                }
            }
        }
    }
}

/// Documents: QuickLook preview of a temporary decrypted copy.
private struct DocumentPage: View {
    let item: MediaItem
    @Environment(\.services) private var services
    @State private var previewURL: URL?
    @State private var isWorking = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
            Text(item.name)
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(Formatters.bytes(item.byteSize))
                .font(.mono(13))
                .foregroundStyle(.white.opacity(0.6))
            Button {
                Task { await open() }
            } label: {
                if isWorking { ProgressView().tint(.white) } else { Text(L10n.Viewer.openDocument) }
            }
            .buttonStyle(.vaultPrimary)
            .frame(maxWidth: 240)
        }
        .padding(32)
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { old, new in
            if new == nil, let old { services?.exporter.cleanup([old]) }
        }
    }

    private func open() async {
        guard let services else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            previewURL = try await services.exporter.decryptToTemporary([item]).first
        } catch {
            services.toasts.error(error)
        }
    }
}
