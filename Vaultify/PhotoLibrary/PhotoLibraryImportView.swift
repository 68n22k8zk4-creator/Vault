import SwiftUI
import Photos

/// "+" → "Whole gallery" / "Hidden from gallery". Access → options (auto-sort offered) → progress → summary.
struct PhotoLibraryImportView: View {
    let source: PhotoLibraryImporter.Source
    /// Where files go when auto-sort is off (the folder "+" was opened in, or the library root).
    var folder: Folder? = nil

    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var status: PHAuthorizationStatus = .notDetermined
    @State private var assets: [PHAsset] = []
    @State private var counts = PhotoLibraryImporter.Counts()
    @State private var selection = Set<String>()
    @State private var options = PhotoLibraryImporter.Options()
    @State private var loaded = false
    @State private var offerAutoSort = false

    private var importer: PhotoLibraryImporter? { services?.libraryImporter }

    var body: some View {
        NavigationStack {
            Group {
                if let importer {
                    switch importer.phase {
                    case .running:
                        progress(importer)
                    case .finished(let summary):
                        finished(summary)
                    case .idle:
                        setup
                    }
                }
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(source == .library ? L10n.LibraryImport.titleLibrary : L10n.LibraryImport.titleHidden)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if importer?.isRunning != true {
                        Button(L10n.Common.cancel) {
                            importer?.reset()
                            dismiss()
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(importer?.isRunning == true)
        .task {
            status = importer?.authorization ?? .denied
            options.deleteOriginals = services?.importer.deleteOriginalsFromPhotos ?? false
            options.hideInVault = source == .hidden
            if status == .authorized || status == .limited { load() }
        }
        .confirmationDialog(L10n.LibraryImport.autoSortOfferTitle, isPresented: $offerAutoSort, titleVisibility: .visible) {
            Button(L10n.LibraryImport.autoSortEnable) {
                options.autoSort = true
                start()
            }
            Button(L10n.LibraryImport.autoSortSkip) { start() }
        } message: {
            Text(L10n.LibraryImport.autoSortOfferMessage)
        }
    }

    // MARK: - Setup

    @ViewBuilder
    private var setup: some View {
        switch status {
        case .authorized, .limited:
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if status == .limited { limitedNote }
                        if source == .hidden { hiddenGrid } else { libraryCard }
                        optionsCard
                        startButton
                    }
                    .padding(16)
                }
            }
        default:
            accessRequest
        }
    }

    private var accessRequest: some View {
        VStack(spacing: 16) {
            Image(systemName: source == .hidden ? "eye.slash.circle" : "photo.stack")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(L10n.LibraryImport.accessTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.LibraryImport.accessMessage)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            if status == .denied || status == .restricted {
                Button(L10n.LibraryImport.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.vaultPrimary)
            } else {
                Button(L10n.LibraryImport.allowAccess) {
                    Task {
                        status = await importer?.requestAccess() ?? .denied
                        if status == .authorized || status == .limited { load() }
                    }
                }
                .buttonStyle(.vaultPrimary)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var limitedNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(VaultPalette.warning)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.LibraryImport.limitedNote)
                    .font(.footnote)
                    .foregroundStyle(palette.textPrimary)
                Button(L10n.LibraryImport.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .padding(14)
        .vaultCard()
    }

    private var libraryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            countRow("photo", L10n.StorageInfo.photos, counts.photos)
            if options.includeVideos { countRow("video", L10n.StorageInfo.videos, counts.videos) }
            countRow("checkmark.circle", L10n.LibraryImport.alreadyImported, counts.alreadyImported)
        }
        .padding(16)
        .vaultCard()
    }

    private var hiddenGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.LibraryImport.hiddenCount(assets.count))
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if !assets.isEmpty {
                    Button(selection.count == assets.count ? L10n.Library.deselectAll : L10n.Library.selectAll) {
                        selection = selection.count == assets.count ? [] : Set(assets.map(\.localIdentifier))
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            if assets.isEmpty {
                Text(L10n.LibraryImport.hiddenEmpty)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4), spacing: 2) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        AssetThumbnail(asset: asset)
                            .aspectRatio(1, contentMode: .fill)
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: selection.contains(asset.localIdentifier) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selection.contains(asset.localIdentifier) ? palette.accent : .white)
                                    .shadow(radius: 2)
                                    .padding(4)
                            }
                            .overlay(alignment: .bottomLeading) {
                                if importer?.isImported(asset) == true {
                                    Image(systemName: "lock.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.white)
                                        .padding(4)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Haptics.selection()
                                if selection.contains(asset.localIdentifier) {
                                    selection.remove(asset.localIdentifier)
                                } else {
                                    selection.insert(asset.localIdentifier)
                                }
                            }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(L10n.LibraryImport.includeVideos, isOn: $options.includeVideos)
                .onChange(of: options.includeVideos) { _, _ in load() }
            if source == .library {
                Toggle(L10n.LibraryImport.includeHidden, isOn: $options.includeHidden)
                    .onChange(of: options.includeHidden) { _, _ in load() }
            }
            Toggle(L10n.LibraryImport.skipImported, isOn: $options.skipImported)
            Toggle(L10n.LibraryImport.hideInVault, isOn: $options.hideInVault)
            Toggle(L10n.Import.deleteOriginalsSetting, isOn: $options.deleteOriginals)
            Divider().overlay(palette.hairline)
            Toggle(isOn: $options.autoSort) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.AutoSort.title)
                    Text(L10n.AutoSort.explainer)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if options.autoSort {
                if AutoSorter.isAdultModelBundled {
                    Picker(L10n.AutoSort.sensitivity, selection: $options.sensitivity) {
                        ForEach(AdultSensitivity.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(L10n.AutoSort.adultNote)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label(L10n.AutoSort.modelMissing, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(VaultPalette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(palette.accent)
        .foregroundStyle(palette.textPrimary)
        .padding(16)
        .vaultCard()
    }

    private var startCount: Int {
        source == .hidden ? selection.count : counts.photos + (options.includeVideos ? counts.videos : 0)
    }

    private var startButton: some View {
        VStack(spacing: 8) {
            Button(L10n.LibraryImport.start(startCount)) {
                if source == .library && !options.autoSort { offerAutoSort = true } else { start() }
            }
            .buttonStyle(.vaultPrimary)
            .disabled(startCount == 0)
            Text(L10n.LibraryImport.startNote)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private func countRow(_ symbol: String, _ title: String, _ value: Int) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(palette.accentSoft).frame(width: 24)
            Text(title).foregroundStyle(palette.textPrimary)
            Spacer()
            Text("\(value)").font(.mono(15)).foregroundStyle(palette.textSecondary)
        }
    }

    // MARK: - Running / finished

    private func progress(_ importer: PhotoLibraryImporter) -> some View {
        VStack(spacing: 16) {
            ZStack {
                ProgressRing(progress: importer.total > 0 ? Double(importer.done) / Double(importer.total) : 0, lineWidth: 6)
                    .frame(width: 120, height: 120)
                Text("\(importer.done)/\(importer.total)")
                    .font(.mono(16))
                    .foregroundStyle(palette.textPrimary)
            }
            Text(L10n.LibraryImport.importing)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            if !importer.currentName.isEmpty {
                Text(importer.currentName)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Text(L10n.LibraryImport.keepOpen)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            Button(L10n.LibraryImport.stop, role: .cancel) { importer.cancel() }
                .buttonStyle(.vaultSecondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func finished(_ summary: PhotoLibraryImporter.Summary) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: summary.failed == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(summary.failed == 0 ? VaultPalette.success : VaultPalette.warning)
                Text(L10n.LibraryImport.doneTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                VStack(spacing: 8) {
                    countRow("tray.and.arrow.down", L10n.LibraryImport.importedCount, summary.imported)
                    if summary.skipped > 0 { countRow("arrow.uturn.right", L10n.LibraryImport.skippedCount, summary.skipped) }
                    if summary.failed > 0 { countRow("xmark.circle", L10n.LibraryImport.failedCount, summary.failed) }
                    if summary.originalsDeleted > 0 {
                        countRow("trash", L10n.LibraryImport.originalsDeletedCount, summary.originalsDeleted)
                    }
                }
                .padding(16)
                .vaultCard()
                if !summary.sorted.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.AutoSort.resultTitle)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        ForEach(SortCategory.allCases.filter { (summary.sorted[$0] ?? 0) > 0 }, id: \.self) { category in
                            HStack {
                                Circle().fill(Color(hexString: category.colorHex)).frame(width: 9, height: 9)
                                Text(category.title).foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text("\(summary.sorted[category] ?? 0)").font(.mono(14)).foregroundStyle(palette.textSecondary)
                            }
                        }
                        if (summary.sorted[.adult] ?? 0) > 0 {
                            Text(L10n.AutoSort.adultHiddenNote)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vaultCard()
                }
                if let reason = summary.stopReason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                Button(L10n.Common.done) {
                    importer?.reset()
                    dismiss()
                }
                .buttonStyle(.vaultPrimary)
            }
            .padding(20)
        }
    }

    // MARK: - Actions

    private func load() {
        guard let importer else { return }
        assets = importer.assets(source: source, includeVideos: options.includeVideos, includeHidden: options.includeHidden)
        counts = importer.counts(of: assets)
        if source == .hidden {
            selection = Set(assets.filter { !importer.isImported($0) }.map(\.localIdentifier))
        }
        loaded = true
    }

    private func start() {
        guard let importer else { return }
        let chosen = source == .hidden ? assets.filter { selection.contains($0.localIdentifier) } : assets
        let options = self.options
        let target = folder
        Task { await importer.run(chosen, options: options, into: target) }
    }
}

/// A Photos thumbnail (never downloads from iCloud just to show the grid).
private struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                palette.surfaceElevated
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
                if asset.mediaType == .video {
                    Image(systemName: "video.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .padding(4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .task(id: asset.localIdentifier) {
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = false
            let size = CGSize(width: 240, height: 240)
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { result, _ in
                if let result { image = result }
            }
        }
    }
}
