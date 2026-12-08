import SwiftUI
import SwiftData

/// One screen for every slice of the library: gallery, folder, category, smart collection, trash.
/// Grid or list, filters, sort, search, multi-select with range selection, and all bulk actions.
struct MediaCollectionView: View {
    let scope: MediaScope
    let title: String
    var folder: Folder?
    var category: MediaCategory?
    var isTabRoot = false

    // No @Query over the whole library here: it re-fetched ~4000 items after every save (even a playback
    // position), which caused the stutters. The list is fetched when `repository.changes` moves instead.
    @Environment(SecurityManager.self) private var security
    @State private var reauth: ReauthTarget?
    @State private var showFolderPINSetup = false

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @AppStorage("vaultify.gallery.layout") private var layoutRaw = "grid"
    @AppStorage("vaultify.gallery.columns") private var columns = 3
    @AppStorage("vaultify.gallery.sort") private var sortRaw = SortField.dateAdded.rawValue
    @AppStorage("vaultify.gallery.ascending") private var ascending = false

    @State private var filter: MediaFilter = .all
    @State private var search = ""
    @State private var isSelecting = false
    @State private var selection: Set<UUID> = []
    @State private var anchorID: UUID?
    @State private var viewer: ViewerContext?
    @State private var exportPayload: ExportPayload?
    @State private var isWorking = false
    @State private var showFolderPicker = false
    @State private var showCategoryPicker = false
    @State private var showPlaylistPicker = false
    @State private var confirmTrash = false
    @State private var confirmDeleteForever = false
    @State private var confirmEmptyTrash = false
    @State private var addFlow: AddFlow?
    @State private var showFolderEditor = false
    @State private var showMoveFolder = false
    @State private var confirmDeleteFolder = false
    @State private var showCategoryEditor = false
    @State private var confirmDeleteCategory = false

    // MARK: - Data

    private var sortField: SortField { SortField(rawValue: sortRaw) ?? .dateAdded }
    private var isGrid: Bool { layoutRaw == "grid" }
    private var isTrash: Bool { scope == .trash }

    /// The filtered, sorted list — cached and recomputed only when `dataKey` changes (it used to be rebuilt
    /// from the whole library several times per redraw, e.g. on every selection tap).
    private var items: [MediaItem] { visibleCache }

    @State private var visibleCache: [MediaItem] = []
    @State private var visibleKey: Int?

    private var dataKey: Int {
        var hasher = Hasher()
        hasher.combine(services?.repository.changes.value ?? 0)
        hasher.combine(scope)
        hasher.combine(filter)
        hasher.combine(search)
        hasher.combine(sortRaw)
        hasher.combine(ascending)
        hasher.combine(security.hiddenRevealed)
        hasher.combine(security.unlockedFolderIDs)
        return hasher.finalize()
    }

    private func computeVisible() -> [MediaItem] {
        guard let context = services?.repository.context else { return [] }
        let allFolders = (try? context.fetch(FetchDescriptor<Folder>())) ?? []
        let protected = MediaQuery.protectedFolderIDs(allFolders)
        var query = MediaQuery(scope: scope, filter: filter, sort: sortField, ascending: ascending, search: search,
                               excludedFolderIDs: protected)
        query.excludedItemIDs = MediaQuery.itemIDs(inFolders: protected, allFolders)
        if case .folder = scope, let folder {
            query.prefilteredByFolder = true
            return query.apply(folder.items)
        }
        var descriptor = FetchDescriptor<MediaItem>(sortBy: [SortDescriptor(\.importedAt, order: .reverse)])
        if scope == .trash {
            descriptor.predicate = #Predicate<MediaItem> { $0.trashedAt != nil }
        } else {
            descriptor.predicate = #Predicate<MediaItem> { $0.trashedAt == nil }
        }
        let allItems = (try? context.fetch(descriptor)) ?? []
        return query.apply(allItems)
    }

    private func refreshVisible() {
        let key = dataKey
        guard key != visibleKey else { return }
        visibleCache = computeVisible()
        visibleKey = key
    }

    private var selectedItems: [MediaItem] {
        visibleCache.filter { selection.contains($0.id) }
    }

    /// Gallery's "Duplicates" chip replaces the grid with the duplicate list.
    private var showsDuplicates: Bool { filter == .duplicates && scope == .library }

    private var showsChips: Bool {
        switch scope {
        case .library, .folder, .category: return true
        case .smart, .trash: return false
        }
    }

    // MARK: - Protection

    /// Hidden collections and protected folders ask for Face ID / passcode once per unlocked session.
    private var lockTarget: ReauthTarget? {
        if scope == .smart(.hidden) && !security.hiddenRevealed { return .hidden }
        if let folder, folder.isLocked, !security.unlockedFolderIDs.contains(folder.id) { return .folder(folder) }
        return nil
    }

    private func applyUnlock(_ target: ReauthTarget) {
        switch target {
        case .hidden:
            security.revealHidden()
            if scope != .smart(.hidden) { filter = .hidden }
        case .folder(let folder):
            security.markFolderUnlocked(folder.id)
        case .settings:
            break
        }
    }

    // MARK: - Body

    var body: some View {
        Group {
            if let target = lockTarget {
                LockedContentView(title: title) { reauth = target }
                    .navigationTitle(title)
                    .navigationBarTitleDisplayMode(isTabRoot ? .large : .inline)
                    .onAppear { reauth = target }
            } else {
                content
            }
        }
        .sheet(item: $reauth) { target in
            ReauthSheet(target: target) { applyUnlock(target) }
                .presentationDetents([.large])
        }
    }

    private var content: some View {
        contentBody
            .onChange(of: dataKey, initial: true) { _, _ in refreshVisible() }
    }

    @ViewBuilder
    private var contentBody: some View {
        let visible = items
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !showsDuplicates { summary(visible) }
                if showsChips { chips }
                if let folder { SubfolderStrip(folder: folder) }
                if isTrash, !visible.isEmpty { trashNote }
                if showsDuplicates {
                    DuplicatePairsSection(columns: columns)
                } else if visibleKey == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if visible.isEmpty {
                    emptyState
                } else if isGrid {
                    grid(visible)
                } else {
                    list(visible)
                }
            }
            .padding(.bottom, TabBarMetrics.contentInset)
        }
        .scrollDismissesKeyboard(.immediately)
        .vaultScreenBackground(palette)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L10n.Library.searchPrompt)
        .navigationTitle(isSelecting ? L10n.Library.selected(selection.count) : title)
        .navigationBarTitleDisplayMode(isTabRoot ? .large : .inline)
        .toolbar { toolbarContent(visible) }
        .overlay(alignment: .bottom) {
            if isSelecting {
                SelectionToolbar(
                    count: selection.count,
                    isTrash: isTrash,
                    allFavorite: !selectedItems.isEmpty && selectedItems.allSatisfy(\.isFavorite),
                    allHidden: !selectedItems.isEmpty && selectedItems.allSatisfy(\.isHidden),
                    inCategory: category != nil,
                    perform: perform
                )
                .padding(.bottom, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if isWorking {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView().controlSize(.large).tint(.white)
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: isSelecting)
        .onChange(of: isSelecting) { _, selecting in
            router.hidesTabBar = selecting
            if !selecting { selection.removeAll(); anchorID = nil }
        }
        .onDisappear {
            if isSelecting { isSelecting = false }
            router.hidesTabBar = false
        }
        .onChange(of: router.archiveSelectionRequested) { _, requested in
            guard requested, isTabRoot else { return }
            router.archiveSelectionRequested = false
            isSelecting = true
            services?.toasts.show(L10n.Actions.selectForArchive, style: .info)
        }
        .fullScreenCover(item: $viewer) { context in
            MediaDetailView(items: context.items, startID: context.startID)
        }
        .sheet(item: $exportPayload, onDismiss: cleanupExport) { payload in
            exportSheet(payload)
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerSheet(title: L10n.Actions.moveTo, excluding: nil) { destination in
                services?.repository.move(selectedItems, to: destination)
                services?.toasts.show(L10n.Actions.moved(selection.count))
                isSelecting = false
            }
        }
        .sheet(isPresented: $showCategoryPicker) {
            CategoryPickerSheet(items: selectedItems)
        }
        .sheet(isPresented: $showPlaylistPicker, onDismiss: { isSelecting = false }) {
            PlaylistPickerSheet(items: selectedItems)
        }
        .sheet(isPresented: $showFolderEditor) {
            if let folder { FolderEditorSheet(mode: .edit(folder)) }
        }
        .sheet(isPresented: $showMoveFolder) {
            if let folder {
                FolderPickerSheet(title: L10n.Folders.moveFolder, excluding: folder) { destination in
                    if services?.repository.move(folder, to: destination) == false {
                        services?.toasts.show(L10n.Folders.cannotMoveIntoItself, style: .error)
                    }
                }
            }
        }
        .sheet(isPresented: $showFolderPINSetup) {
            if let folder { FolderPINSetupSheet(folder: folder) }
        }
        .sheet(isPresented: $showCategoryEditor) {
            if let category { CategoryEditorSheet(category: category) }
        }
        .addFlowPresenter(flow: $addFlow, folder: folder)
        .confirmationDialog(L10n.Actions.trashConfirm(selection.count), isPresented: $confirmTrash, titleVisibility: .visible) {
            Button(L10n.Actions.moveToTrash, role: .destructive) {
                services?.repository.trash(selectedItems)
                services?.toasts.show(L10n.Actions.trashed(selection.count))
                isSelecting = false
            }
        }
        .confirmationDialog(L10n.Trash.deleteForeverConfirm(selection.count), isPresented: $confirmDeleteForever, titleVisibility: .visible) {
            Button(L10n.Trash.deleteForever, role: .destructive) {
                services?.repository.deletePermanently(selectedItems)
                isSelecting = false
            }
        }
        .confirmationDialog(L10n.Trash.emptyConfirm, isPresented: $confirmEmptyTrash, titleVisibility: .visible) {
            Button(L10n.Trash.empty, role: .destructive) {
                services?.repository.emptyTrash()
            }
        }
        .confirmationDialog(L10n.Folders.deleteTitle, isPresented: $confirmDeleteFolder, titleVisibility: .visible) {
            Button(L10n.Folders.deleteKeepFiles, role: .destructive) { deleteFolder(trashFiles: false) }
            Button(L10n.Folders.deleteWithFiles, role: .destructive) { deleteFolder(trashFiles: true) }
        } message: {
            Text(L10n.Folders.deleteMessage)
        }
        .confirmationDialog(L10n.Categories.deleteTitle, isPresented: $confirmDeleteCategory, titleVisibility: .visible) {
            Button(L10n.Categories.delete, role: .destructive) {
                if let category { services?.repository.delete(category) }
                dismiss()
            }
        } message: {
            Text(L10n.Categories.deleteMessage)
        }
    }

    // MARK: - Header

    private func summary(_ visible: [MediaItem]) -> some View {
        let bytes = visible.reduce(Int64(0)) { $0 + $1.byteSize }
        return Text(verbatim: "\(L10n.Empty.files(visible.count)) · \(Formatters.bytes(bytes))")
            .font(.mono(13))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 10)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MediaFilter.allCases.filter { $0 != .duplicates || scope == .library }) { option in
                    let selected = filter == option
                    Button {
                        Haptics.selection()
                        if option == .hidden && !security.hiddenRevealed {
                            reauth = .hidden
                        } else {
                            filter = option
                        }
                    } label: {
                        Text(option.title)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? palette.background : palette.textPrimary)
                            .padding(.horizontal, 15)
                            .frame(height: 34)
                            .background(Capsule().fill(selected ? palette.textPrimary : palette.surface))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 14)
    }

    private var trashNote: some View {
        let days = services?.repository.trashRetentionDays ?? 30
        return Text(days > 0 ? L10n.Trash.autoDelete(days) : L10n.Trash.keptForever)
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
    }

    @ViewBuilder
    private var emptyState: some View {
        if isTrash {
            EmptyStateView(symbol: "trash", title: L10n.Trash.emptyTitle, message: L10n.Trash.emptyMessage)
        } else if scope == .library && search.isEmpty && filter == .all {
            VStack(spacing: 0) {
                EmptyStateView(symbol: "photo.stack", title: L10n.Empty.galleryTitle, message: L10n.Library.emptyMessage)
                Button(L10n.Library.importAction) { router.isAddMenuPresented = true }
                    .buttonStyle(.vaultPrimary)
                    .frame(maxWidth: 260)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            EmptyStateView(symbol: "magnifyingglass", title: L10n.Library.nothingFound, message: L10n.Library.nothingFoundMessage)
        }
    }

    // MARK: - Content

    private func grid(_ visible: [MediaItem]) -> some View {
        let count = min(max(columns, 2), 6)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: count), spacing: 2) {
            ForEach(visible, id: \.id) { item in
                MediaGridCell(item: item, isSelecting: isSelecting, isSelected: selection.contains(item.id))
                    .onTapGesture { tap(item, in: visible) }
                    .modifier(ItemGestures(isSelecting: isSelecting,
                                           onRangeSelect: { selectRange(to: item, in: visible) },
                                           menu: { itemMenu(item) },
                                           preview: { QuickPreview(item: item) }))
            }
        }
    }

    private func list(_ visible: [MediaItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(visible, id: \.id) { item in
                MediaListRow(item: item, isSelecting: isSelecting, isSelected: selection.contains(item.id))
                    .onTapGesture { tap(item, in: visible) }
                    .modifier(ItemGestures(isSelecting: isSelecting,
                                           onRangeSelect: { selectRange(to: item, in: visible) },
                                           menu: { itemMenu(item) },
                                           preview: { QuickPreview(item: item) }))
                Rectangle().fill(palette.hairline).frame(height: 1).padding(.leading, 84)
            }
        }
    }

    @ViewBuilder
    private func itemMenu(_ item: MediaItem) -> some View {
        if isTrash {
            Button { services?.repository.restore([item]) } label: {
                Label(L10n.Trash.restore, systemImage: "arrow.uturn.backward")
            }
        } else {
            Button { services?.repository.toggleFavorite([item]) } label: {
                Label(item.isFavorite ? L10n.Actions.unfavorite : L10n.Actions.favorite,
                      systemImage: item.isFavorite ? "heart.slash" : "heart")
            }
            Button {
                selection = [item.id]
                showFolderPicker = true
            } label: {
                Label(L10n.Actions.move, systemImage: "folder")
            }
            Button {
                selection = [item.id]
                Task { await export(.share) }
            } label: {
                Label(L10n.Actions.share, systemImage: "square.and.arrow.up")
            }
            if let folder, item.kind != .document {
                Button { services?.repository.setCover(folder, item: item) } label: {
                    Label(L10n.Folders.setCover, systemImage: "photo.badge.checkmark")
                }
            }
            Button(role: .destructive) { services?.repository.trash([item]) } label: {
                Label(L10n.Actions.moveToTrash, systemImage: "trash")
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private func toolbarContent(_ visible: [MediaItem]) -> some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                Button(selection.count == visible.count ? L10n.Library.deselectAll : L10n.Library.selectAll) {
                    if selection.count == visible.count {
                        selection.removeAll()
                    } else {
                        selection = Set(visible.map(\.id))
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.Common.done) { isSelecting = false }
                    .fontWeight(.semibold)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.Library.select) { isSelecting = true }
                    .disabled(visible.isEmpty || showsDuplicates)
            }
            ToolbarItem(placement: .topBarTrailing) {
                optionsMenu
            }
        }
    }

    private var optionsMenu: some View {
        Menu {
            Picker(L10n.Library.layout, selection: $layoutRaw) {
                Label(L10n.Library.layoutGrid, systemImage: "square.grid.3x3").tag("grid")
                Label(L10n.Library.layoutList, systemImage: "list.bullet").tag("list")
            }
            if isGrid {
                Picker(L10n.Library.columns, selection: $columns) {
                    ForEach(2...6, id: \.self) { value in
                        Text(verbatim: "\(value)").tag(value)
                    }
                }
                .pickerStyle(.menu)
            }
            Section(L10n.Library.sortBy) {
                Picker(L10n.Library.sortBy, selection: $sortRaw) {
                    ForEach(SortField.allCases) { field in
                        Text(field.title).tag(field.rawValue)
                    }
                }
                Picker(L10n.Library.order, selection: $ascending) {
                    Label(L10n.Library.descending, systemImage: "arrow.down").tag(false)
                    Label(L10n.Library.ascending, systemImage: "arrow.up").tag(true)
                }
            }
            if let folder {
                Section(folder.name) {
                    Button { addFlow = .importPhotos } label: { Label(L10n.AddMenu.importPhotos, systemImage: "photo.on.rectangle") }
                    Button { addFlow = .importFiles } label: { Label(L10n.AddMenu.importFiles, systemImage: "doc") }
                    Button { addFlow = .newFolder } label: { Label(L10n.Folders.newSubfolder, systemImage: "folder.badge.plus") }
                    Button { showFolderEditor = true } label: { Label(L10n.Folders.edit, systemImage: "pencil") }
                    Button { showMoveFolder = true } label: { Label(L10n.Folders.moveFolder, systemImage: "arrow.turn.down.right") }
                    Menu {
                        Button {
                            services?.repository.setFolderFlags(folder, hidden: !folder.isHidden, locked: folder.isLocked)
                        } label: {
                            Label(folder.isHidden ? L10n.Protection.showFolder : L10n.Protection.hideFolder,
                                  systemImage: folder.isHidden ? "eye" : "eye.slash")
                        }
                        Button {
                            let lock = !folder.isLocked
                            services?.repository.setFolderFlags(folder, hidden: folder.isHidden, locked: lock)
                            if lock { security.markFolderUnlocked(folder.id) } else { services?.folderLocks.removePIN(for: folder.id) }
                        } label: {
                            Label(folder.isLocked ? L10n.Protection.unprotectFolder : L10n.Protection.protectFolder,
                                  systemImage: folder.isLocked ? "lock.open" : "lock")
                        }
                        if folder.isLocked {
                            if services?.folderLocks.hasPIN(for: folder.id) == true {
                                Button(role: .destructive) { services?.folderLocks.removePIN(for: folder.id) } label: {
                                    Label(L10n.Protection.removeFolderPIN, systemImage: "number.circle")
                                }
                            } else {
                                Button { showFolderPINSetup = true } label: {
                                    Label(L10n.Protection.setFolderPIN, systemImage: "number.circle")
                                }
                            }
                        }
                    } label: {
                        Label(L10n.Protection.title, systemImage: "lock.shield")
                    }
                    Button(role: .destructive) { confirmDeleteFolder = true } label: { Label(L10n.Folders.delete, systemImage: "trash") }
                }
            }
            if category != nil {
                Section {
                    Button { showCategoryEditor = true } label: { Label(L10n.Categories.edit, systemImage: "pencil") }
                    Button(role: .destructive) { confirmDeleteCategory = true } label: { Label(L10n.Categories.delete, systemImage: "trash") }
                }
            }
            if isTrash {
                Section {
                    Button(role: .destructive) { confirmEmptyTrash = true } label: { Label(L10n.Trash.empty, systemImage: "trash.slash") }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .accessibilityLabel(L10n.Library.options)
        }
    }

    // MARK: - Selection

    private func tap(_ item: MediaItem, in visible: [MediaItem]) {
        if isSelecting {
            Haptics.selection()
            if selection.contains(item.id) {
                selection.remove(item.id)
            } else {
                selection.insert(item.id)
                anchorID = item.id
            }
        } else if item.kind == .video, !isTrash {
            services?.player.play(item, queue: visible)
        } else {
            viewer = ViewerContext(items: visible, startID: item.id)
        }
    }

    /// Long press while selecting: selects everything between the last tapped item and this one.
    private func selectRange(to item: MediaItem, in visible: [MediaItem]) {
        guard let anchorID,
              let from = visible.firstIndex(where: { $0.id == anchorID }),
              let to = visible.firstIndex(where: { $0.id == item.id }) else {
            selection.insert(item.id)
            self.anchorID = item.id
            return
        }
        Haptics.impact(.medium)
        for index in min(from, to)...max(from, to) {
            selection.insert(visible[index].id)
        }
        self.anchorID = item.id
    }

    // MARK: - Actions

    private func perform(_ action: SelectionAction) {
        guard let services, !selectedItems.isEmpty else { return }
        let items = selectedItems
        switch action {
        case .trash: confirmTrash = true
        case .move: showFolderPicker = true
        case .favorite:
            services.repository.toggleFavorite(items)
        case .hide:
            let hide = !items.allSatisfy(\.isHidden)
            services.repository.setHidden(items, hidden: hide)
            services.toasts.show(hide ? L10n.Actions.hidden(items.count) : L10n.Actions.unhidden(items.count))
            isSelecting = false
        case .category: showCategoryPicker = true
        case .playlist: showPlaylistPicker = true
        case .removeFromCategory:
            if let category {
                services.repository.remove(category, from: items)
                isSelecting = false
            }
        case .share: Task { await export(.share) }
        case .saveToFiles: Task { await export(.files) }
        case .saveToPhotos: Task { await export(.photos) }
        case .zip: Task { await export(.zip) }
        case .restore:
            services.repository.restore(items)
            services.toasts.show(L10n.Trash.restored(items.count))
            isSelecting = false
        case .deleteForever: confirmDeleteForever = true
        }
    }

    private enum ExportKind { case share, files, photos, zip }

    private func export(_ kind: ExportKind) async {
        guard let services else { return }
        let items = selectedItems
        guard !items.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch kind {
            case .share:
                let urls = try await services.exporter.decryptToTemporary(items)
                exportPayload = ExportPayload(urls: urls, mode: .share)
            case .files:
                let urls = try await services.exporter.decryptToTemporary(items)
                exportPayload = ExportPayload(urls: urls, mode: .files)
            case .zip:
                let zip = try await services.exporter.makeZip(items)
                exportPayload = ExportPayload(urls: [zip], mode: .share)
            case .photos:
                let count = try await services.exporter.saveToPhotos(items)
                services.toasts.show(L10n.Actions.savedToPhotos(count))
                isSelecting = false
            }
        } catch {
            services.toasts.error(error)
        }
    }

    @ViewBuilder
    private func exportSheet(_ payload: ExportPayload) -> some View {
        switch payload.mode {
        case .share:
            ShareSheet(items: payload.urls) { exportPayload = nil }
                .presentationDetents([.medium, .large])
        case .files:
            DocumentExportPicker(urls: payload.urls) { saved in
                if saved { services?.toasts.show(L10n.Actions.savedToFiles) }
                exportPayload = nil
            }
        }
    }

    private func cleanupExport() {
        // Plaintext copies are removed as soon as the sheet closes.
        services?.storage.clearTemporaryExports()
        isSelecting = false
    }

    private func deleteFolder(trashFiles: Bool) {
        guard let folder else { return }
        services?.repository.delete(folder, trashFiles: trashFiles)
        dismiss()
    }
}

// MARK: - Supporting types

struct ViewerContext: Identifiable {
    let id = UUID()
    let items: [MediaItem]
    let startID: UUID
}

/// Outside selection: long press opens a context menu with a quick preview.
/// While selecting: long press selects a range.
private struct ItemGestures<MenuContent: View, Preview: View>: ViewModifier {
    let isSelecting: Bool
    let onRangeSelect: () -> Void
    @ViewBuilder let menu: () -> MenuContent
    @ViewBuilder let preview: () -> Preview

    @ViewBuilder
    func body(content: Content) -> some View {
        if isSelecting {
            content.onLongPressGesture(minimumDuration: 0.35) { onRangeSelect() }
        } else {
            content.contextMenu { menu() } preview: { preview() }
        }
    }
}

/// Larger preview shown in the context menu ("quick look" without opening the viewer).
private struct QuickPreview: View {
    let item: MediaItem
    @Environment(\.vaultPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MediaThumbnail(item: item)
                .frame(width: 300, height: previewHeight)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: "\(Formatters.bytes(item.byteSize)) · \(Formatters.date(item.createdAt, locale: locale))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .frame(width: 300)
    }

    private var previewHeight: CGFloat {
        guard item.width > 0, item.height > 0 else { return 300 }
        return min(420, max(160, 300 * CGFloat(item.height) / CGFloat(item.width)))
    }
}
