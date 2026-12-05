import SwiftUI
import SwiftData

/// Folders tab: smart collections, user folders (nested), categories, trash.
struct FoldersView: View {
    @Query(sort: \Folder.createdAt) private var folders: [Folder]
    @Query(sort: \MediaCategory.name) private var categories: [MediaCategory]
    @Query(filter: #Predicate<MediaItem> { $0.trashedAt != nil }) private var trashed: [MediaItem]
    @Query(filter: #Predicate<MediaItem> { $0.trashedAt == nil }) private var active: [MediaItem]
    @Query private var playlists: [Playlist]

    @Environment(\.vaultPalette) private var palette
    @Environment(SecurityManager.self) private var security
    @State private var reauth: ReauthTarget?
    @AppStorage("vaultify.folders.sort") private var sortRaw = "date"
    @State private var search = ""
    @State private var addFlow: AddFlow?

    private var rootFolders: [Folder] {
        let visible = folders.filter { !$0.isHidden || security.hiddenRevealed }
        let roots = visible.filter { $0.parent == nil }
        let filtered = search.isEmpty ? roots : visible.filter { $0.name.localizedCaseInsensitiveContains(search) }
        switch sortRaw {
        case "name": return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "count": return filtered.sorted { $0.items.count > $1.items.count }
        default: return filtered.sorted { $0.createdAt > $1.createdAt }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if search.isEmpty { smartGrid }
                    foldersSection
                    if search.isEmpty { categoriesSection }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, TabBarMetrics.contentInset)
            }
            .vaultScreenBackground(palette)
            .searchable(text: $search, prompt: L10n.Folders.searchPrompt)
            .navigationTitle(L10n.Tabs.folders)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker(L10n.Library.sortBy, selection: $sortRaw) {
                            Text(L10n.Folders.sortDate).tag("date")
                            Text(L10n.Library.sortName).tag("name")
                            Text(L10n.Folders.sortCount).tag("count")
                        }
                        Divider()
                        if security.hiddenRevealed {
                            Button { security.concealHidden() } label: {
                                Label(L10n.Protection.concealHidden, systemImage: "eye.slash")
                            }
                        } else {
                            Button { reauth = .hidden } label: {
                                Label(L10n.Protection.revealHidden, systemImage: "eye")
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .accessibilityLabel(L10n.Library.sortBy)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addFlow = .newFolder } label: { Image(systemName: "folder.badge.plus") }
                        .accessibilityLabel(L10n.AddMenu.createFolder)
                }
            }
            .addFlowPresenter(flow: $addFlow, folder: nil)
            .sheet(item: $reauth) { target in
                ReauthSheet(target: target) { security.revealHidden() }
            }
        }
    }

    // MARK: - Sections

    private var smartGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(SmartCollection.allCases) { smart in
                NavigationLink {
                    MediaCollectionView(scope: .smart(smart), title: smart.title)
                } label: {
                    smartTile(symbol: smart.symbol, title: smart.title, count: count(for: smart))
                }
                .buttonStyle(.plain)
            }
            NavigationLink {
                MediaCollectionView(scope: .trash, title: L10n.Trash.title)
            } label: {
                smartTile(symbol: "trash", title: L10n.Trash.title, count: trashed.count)
            }
            .buttonStyle(.plain)
            NavigationLink {
                PlaylistsView()
            } label: {
                smartTile(symbol: "music.note.list", title: L10n.Playlists.title, count: playlists.count)
            }
            .buttonStyle(.plain)
        }
    }

    private func smartTile(symbol: String, title: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.accentSoft)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(verbatim: "\(count)")
                    .font(.mono(12))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .vaultCard(cornerRadius: 14)
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Folders.myFolders)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            if rootFolders.isEmpty {
                Button { addFlow = .newFolder } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.accentSoft)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(search.isEmpty ? L10n.Empty.foldersTitle : L10n.Library.nothingFound)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L10n.Folders.emptyHint)
                                .font(.footnote)
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .vaultCard()
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 18) {
                    ForEach(rootFolders, id: \.id) { folder in
                        NavigationLink {
                            FolderDetailView(folder: folder)
                        } label: {
                            FolderCard(folder: folder)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.Categories.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Button { addFlow = .newCategory } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.accentSoft)
                }
                .accessibilityLabel(L10n.AddMenu.createCategory)
            }
            if categories.isEmpty {
                Text(L10n.Categories.emptyHint)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                    ForEach(categories, id: \.id) { category in
                        NavigationLink {
                            MediaCollectionView(scope: .category(category.id), title: category.name, category: category)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: category.symbol)
                                    .foregroundStyle(Color(hexString: category.colorHex))
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(category.name)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(verbatim: "\(category.items.filter { $0.trashedAt == nil }.count)")
                                        .font(.mono(12))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .vaultCard(cornerRadius: 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func count(for smart: SmartCollection) -> Int {
        let recentLimit = Date().addingTimeInterval(-MediaRepository.recentWindow)
        switch smart {
        case .favorites: return active.filter { $0.isFavorite && !$0.isHidden }.count
        case .recent: return active.filter { $0.importedAt >= recentLimit && !$0.isHidden }.count
        case .large: return active.filter { $0.byteSize >= MediaRepository.largeFileThreshold && !$0.isHidden }.count
        case .hidden: return active.filter(\.isHidden).count
        }
    }
}
