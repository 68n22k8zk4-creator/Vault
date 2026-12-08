import SwiftUI
import SwiftData
import QuickLook

/// Full-screen viewer: swipe between items, pinch/double-tap zoom, swipe down to close.
///
/// Performance notes (≈4000 items): the pager is a lazy horizontal scroll view (only the visible page and its
/// neighbours exist), the swipe-down offset lives in its own small view so dragging doesn't rebuild the pager,
/// the list is handed in (no library-wide @Query), and neighbouring photos are decoded ahead into a cache.
struct MediaDetailView: View {
    @Environment(\.services) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var items: [MediaItem]
    @State private var currentID: UUID?
    @State private var chromeVisible = true
    @State private var isZoomed = false
    @State private var showInfo = false
    @State private var showFolderPicker = false
    @State private var showCategoryPicker = false
    @State private var confirmTrash = false
    @State private var exportPayload: ExportPayload?
    @State private var isWorking = false

    init(items: [MediaItem], startID: UUID) {
        _items = State(initialValue: items)
        _currentID = State(initialValue: startID)
    }

    private var current: MediaItem? {
        guard let currentID else { return nil }
        return items.first { $0.id == currentID }
    }

    var body: some View {
        ZStack {
            DismissDragContainer(isEnabled: !isZoomed, onDismiss: { dismiss() }) {
                ViewerPager(
                    items: items,
                    currentID: $currentID,
                    isZoomed: $isZoomed,
                    onPlay: { video in
                        let queue = items
                        dismiss()
                        services?.player.play(video, queue: queue)
                    },
                    onTap: {
                        withAnimation(.easeOut(duration: 0.2)) { chromeVisible.toggle() }
                    }
                )
            }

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
        .onChange(of: services?.repository.changes.value) { _, _ in dropRemovedItems() }
        .onDisappear { ViewerImageCache.shared.removeAll() }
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

    /// After a delete / move to trash: the item leaves the pager and the next one is shown.
    private func dropRemovedItems() {
        let remaining = items.filter { $0.modelContext != nil && $0.trashedAt == nil }
        guard remaining.count != items.count else { return }
        if remaining.isEmpty {
            dismiss()
            return
        }
        if let currentID, !remaining.contains(where: { $0.id == currentID }) {
            let oldIndex = items.firstIndex { $0.id == currentID } ?? 0
            self.currentID = remaining[min(oldIndex, remaining.count - 1)].id
        }
        items = remaining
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

// MARK: - Pager

/// Swipe down to close. Holds the drag offset itself, so dragging redraws only this wrapper — not the pager.
private struct DismissDragContainer<Content: View>: View {
    let isEnabled: Bool
    let onDismiss: () -> Void
    let content: Content
    @State private var offset: CGFloat = 0

    init(isEnabled: Bool, onDismiss: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.isEnabled = isEnabled
        self.onDismiss = onDismiss
        self.content = content()
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(1 - min(0.6, Double(offset / 600)))
                .ignoresSafeArea()
            content
                .offset(y: offset)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onChanged { value in
                            guard isEnabled, value.translation.height > 0,
                                  abs(value.translation.height) > abs(value.translation.width) else { return }
                            offset = value.translation.height
                        }
                        .onEnded { _ in
                            if offset > 140 {
                                onDismiss()
                            } else if offset != 0 {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { offset = 0 }
                            }
                        }
                )
        }
    }
}

/// Lazy paging: only pages on or next to the screen are created.
private struct ViewerPager: View {
    let items: [MediaItem]
    @Binding var currentID: UUID?
    @Binding var isZoomed: Bool
    let onPlay: (MediaItem) -> Void
    let onTap: () -> Void

    @Environment(\.services) private var services
    @State private var didScrollToStart = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(items, id: \.id) { item in
                        MediaPage(item: item, isZoomed: $isZoomed, onPlay: onPlay, onTap: onTap)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .clipped()
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentID)
            .scrollIndicators(.hidden)
            .scrollDisabled(isZoomed)
            .ignoresSafeArea()
            .onAppear {
                guard !didScrollToStart, let currentID else { return }
                didScrollToStart = true
                proxy.scrollTo(currentID)
                preloadNeighbours(of: currentID)
            }
            .onChange(of: currentID) { _, id in
                if let id { preloadNeighbours(of: id) }
            }
        }
    }

    /// Decodes the photos right before and after the current one, so swiping shows them immediately.
    private func preloadNeighbours(of id: UUID) {
        guard let services, let index = items.firstIndex(where: { $0.id == id }) else { return }
        for offset in [1, -1, 2] {
            let neighbour = index + offset
            guard items.indices.contains(neighbour) else { continue }
            let item = items[neighbour]
            guard item.kind == .photo || item.kind == .gif else { continue }
            Task { _ = await ViewerImageCache.shared.load(item, services: services) }
        }
    }
}

/// Decoded full-screen images of the viewer (screen-sized, ~10 of them at most).
@MainActor
final class ViewerImageCache {
    static let shared = ViewerImageCache()

    private let cache = NSCache<NSUUID, DecodedImageBox>()
    private var loading: [UUID: Task<DecodedImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 180 * 1024 * 1024
    }

    func image(for id: UUID) -> DecodedImage? {
        cache.object(forKey: id as NSUUID)?.value
    }

    func removeAll() {
        cache.removeAllObjects()
        loading.values.forEach { $0.cancel() }
        loading.removeAll()
    }

    /// Decrypts and decodes once; concurrent requests for the same item share the work.
    func load(_ item: MediaItem, services: Services) async -> DecodedImage? {
        let id = item.id
        if let cached = image(for: id) { return cached }
        if let running = loading[id] { return await running.value }
        guard let key = services.security.masterKey else { return nil }
        let url = services.repository.fileURL(for: item)
        let isGIF = item.kind == .gif
        // Screen resolution is enough for viewing (was 1.5× — about twice the pixels to decode per photo).
        let maxPixel = Int(max(UIScreen.main.nativeBounds.width, UIScreen.main.nativeBounds.height))
        let task = Task.detached(priority: .userInitiated) { () -> DecodedImage? in
            guard let reader = try? EncryptedFileReader(url: url, masterKey: key),
                  let data = try? reader.readAll(),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            if isGIF, let animated = ImageDecoding.animatedImage(source) {
                return DecodedImage(image: animated, animated: true)
            }
            guard let image = ImageDecoding.downsample(source, maxPixel: maxPixel) else { return nil }
            return DecodedImage(image: image, animated: false)
        }
        loading[id] = task
        let result = await task.value
        loading[id] = nil
        if let result {
            let size = result.image.size
            let frames = max(result.image.images?.count ?? 1, 1)
            let cost = Int(size.width * size.height * result.image.scale * result.image.scale * 4) * frames
            cache.setObject(DecodedImageBox(result), forKey: id as NSUUID, cost: cost)
        }
        return result
    }
}

final class DecodedImageBox {
    let value: DecodedImage
    init(_ value: DecodedImage) { self.value = value }
}

// MARK: - Page

/// One page of the viewer. Exists only while near the screen.
private struct MediaPage: View {
    let item: MediaItem
    @Binding var isZoomed: Bool
    let onPlay: (MediaItem) -> Void
    let onTap: () -> Void

    var body: some View {
        Group {
            switch item.kind {
            case .photo, .gif:
                PhotoPage(item: item, isZoomed: $isZoomed, onTap: onTap)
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
struct DecodedImage: @unchecked Sendable {
    let image: UIImage
    let animated: Bool
}

private struct PhotoPage: View {
    let item: MediaItem
    @Binding var isZoomed: Bool
    let onTap: () -> Void

    @Environment(\.services) private var services
    @State private var decoded: DecodedImage?
    @State private var failed = false

    init(item: MediaItem, isZoomed: Binding<Bool>, onTap: @escaping () -> Void) {
        self.item = item
        _isZoomed = isZoomed
        self.onTap = onTap
        // Already decoded in advance (neighbour preloading) → shown in the very first frame.
        _decoded = State(initialValue: ViewerImageCache.shared.image(for: item.id))
    }

    var body: some View {
        ZStack {
            if let decoded {
                ZoomableImageView(image: decoded.image, isZoomed: $isZoomed, onSingleTap: onTap)
            } else if failed {
                Label(L10n.Errors.fileCorrupted, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                MediaThumbnail(item: item)
                    .aspectRatio(CGFloat(max(item.width, 1)) / CGFloat(max(item.height, 1)), contentMode: .fit)
                    .onTapGesture(perform: onTap)
            }
        }
        .task(id: item.id) { await load() }
    }

    private func load() async {
        guard decoded == nil, let services else { return }
        if let result = await ViewerImageCache.shared.load(item, services: services) {
            decoded = result
        } else if !Task.isCancelled {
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
