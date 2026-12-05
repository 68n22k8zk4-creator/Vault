import SwiftUI
import SwiftData

/// All playlists.
struct PlaylistsView: View {
    @Query(sort: \Playlist.createdAt, order: .reverse) private var playlists: [Playlist]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        List {
            if playlists.isEmpty {
                Text(L10n.Playlists.emptyHint)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(palette.surface)
            }
            ForEach(playlists, id: \.id) { playlist in
                NavigationLink {
                    PlaylistDetailView(playlist: playlist)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .foregroundStyle(palette.accentSoft)
                            .frame(width: 26)
                        Text(playlist.name).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text(verbatim: "\(playlist.itemIDs.count)")
                            .font(.mono(13))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .listRowBackground(palette.surface)
            }
            .onDelete { offsets in
                offsets.map { playlists[$0] }.forEach { services?.repository.context.delete($0) }
                services?.repository.save()
            }
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Playlists.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showCreate = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L10n.Playlists.create)
            }
        }
        .alert(L10n.Playlists.create, isPresented: $showCreate) {
            TextField(L10n.Playlists.namePlaceholder, text: $newName)
            Button(L10n.Common.cancel, role: .cancel) { newName = "" }
            Button(L10n.Common.done) {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, let services else { return }
                services.repository.context.insert(Playlist(name: name))
                services.repository.save()
                newName = ""
            }
        }
    }
}

/// One playlist: play, shuffle, reorder, remove.
struct PlaylistDetailView: View {
    let playlist: Playlist
    @Query private var allItems: [MediaItem]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette

    private var items: [MediaItem] {
        let byID = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return playlist.itemIDs.compactMap { byID[$0] }.filter { $0.trashedAt == nil }
    }

    var body: some View {
        let list = items
        List {
            Section {
                HStack(spacing: 12) {
                    Button { play(list) } label: { Label(L10n.Player.play, systemImage: "play.fill") }
                        .buttonStyle(.vaultPrimary)
                    Button { play(list.shuffled()) } label: { Label(L10n.Playlists.shuffle, systemImage: "shuffle") }
                        .buttonStyle(.vaultSecondary)
                }
                .disabled(list.filter { $0.kind == .video }.isEmpty)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(list, id: \.id) { item in
                HStack(spacing: 12) {
                    MediaThumbnail(item: item)
                        .frame(width: 72, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.subheadline).foregroundStyle(palette.textPrimary).lineLimit(1)
                        Text(verbatim: "\(Formatters.bytes(item.byteSize))\(item.kind == .video ? " · " + Formatters.duration(item.duration) : "")")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if item.kind == .video { services?.player.play(item, queue: list) }
                }
                .listRowBackground(palette.surface)
            }
            .onMove { from, to in
                var ids = playlist.itemIDs
                ids.move(fromOffsets: from, toOffset: to)
                playlist.itemIDs = ids
                services?.repository.save()
            }
            .onDelete { offsets in
                let removed = Set(offsets.map { list[$0].id })
                playlist.itemIDs.removeAll { removed.contains($0) }
                services?.repository.save()
            }
        }
        .vaultListStyle(palette)
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func play(_ list: [MediaItem]) {
        guard let first = list.first(where: { $0.kind == .video }) else { return }
        services?.player.play(first, queue: list)
    }
}

/// Add selected items to a playlist (or a new one).
struct PlaylistPickerSheet: View {
    let items: [MediaItem]
    @Query(sort: \Playlist.createdAt, order: .reverse) private var playlists: [Playlist]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Button { showCreate = true } label: {
                    Label(L10n.Playlists.create, systemImage: "plus")
                        .foregroundStyle(palette.accentSoft)
                }
                .listRowBackground(palette.surface)
                ForEach(playlists, id: \.id) { playlist in
                    Button { add(to: playlist) } label: {
                        HStack {
                            Text(playlist.name).foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text(verbatim: "\(playlist.itemIDs.count)").font(.mono(13)).foregroundStyle(palette.textSecondary)
                        }
                    }
                    .listRowBackground(palette.surface)
                }
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Playlists.addTo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.Common.cancel) { dismiss() } }
            }
            .alert(L10n.Playlists.create, isPresented: $showCreate) {
                TextField(L10n.Playlists.namePlaceholder, text: $newName)
                Button(L10n.Common.cancel, role: .cancel) { newName = "" }
                Button(L10n.Common.done) {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty, let services else { return }
                    let playlist = Playlist(name: name)
                    services.repository.context.insert(playlist)
                    add(to: playlist)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add(to playlist: Playlist) {
        let existing = Set(playlist.itemIDs)
        playlist.itemIDs.append(contentsOf: items.map(\.id).filter { !existing.contains($0) })
        services?.repository.save()
        services?.toasts.show(L10n.Playlists.added(items.count, playlist.name))
        dismiss()
    }
}
