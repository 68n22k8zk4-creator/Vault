import SwiftUI
import SwiftData

/// Lists media found on the page; the user picks files, a folder and Favorites, then they are downloaded
/// into the vault. Protected streams are listed with the reason they cannot be saved.
struct SaveMediaSheet: View {
    let tab: BrowserTab

    @Environment(BrowserManager.self) private var browser
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Folder.name) private var folders: [Folder]

    @State private var found: [FoundMedia] = []
    @State private var isScanning = true
    @State private var selected: Set<UUID> = []
    @State private var folderID: UUID?
    @State private var favorite = false
    @State private var showFolderPicker = false

    private var downloadable: [FoundMedia] { found.filter { $0.support == .downloadable } }
    private var unsupported: [FoundMedia] { found.filter { $0.support != .downloadable } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showFolderPicker = true } label: {
                        HStack {
                            SettingsRowLabel(symbol: "folder", title: L10n.Downloads.saveTo, detail: nil)
                            Spacer()
                            Text(folders.first { $0.id == folderID }?.name ?? L10n.Folders.noFolder)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    Toggle(isOn: $favorite) {
                        SettingsRowLabel(symbol: "heart", title: L10n.Library.filterFavorites, detail: nil)
                    }
                }
                .listRowBackground(palette.surface)

                if isScanning {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                } else if found.isEmpty {
                    Text(L10n.Browser.noMediaFound)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                } else {
                    if !downloadable.isEmpty {
                        Section(L10n.Browser.foundMedia) {
                            ForEach(downloadable) { media in
                                row(media, enabled: true)
                            }
                        }
                        .listRowBackground(palette.surface)
                    }
                    if !unsupported.isEmpty {
                        Section {
                            ForEach(unsupported) { media in
                                row(media, enabled: false)
                            }
                        } header: {
                            Text(L10n.Browser.cannotSave)
                        } footer: {
                            Text(L10n.Browser.cannotSaveReason)
                        }
                        .listRowBackground(palette.surface)
                    }
                }
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Browser.saveMedia)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.Common.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Browser.saveCount(selected.count)) { save() }
                        .disabled(selected.isEmpty)
                }
            }
            .sheet(isPresented: $showFolderPicker) {
                FolderPickerSheet(title: L10n.Downloads.saveTo, excluding: nil) { folder in
                    folderID = folder?.id
                }
            }
            .task {
                folderID = services?.downloads.defaultFolderID
                found = await MediaSniffer.scan(tab.webView)
                if let first = downloadable.first { selected = [first.id] }
                isScanning = false
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ media: FoundMedia, enabled: Bool) -> some View {
        Button {
            guard enabled else { return }
            Haptics.selection()
            if selected.contains(media.id) { selected.remove(media.id) } else { selected.insert(media.id) }
        } label: {
            HStack(spacing: 12) {
                if enabled {
                    Image(systemName: selected.contains(media.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 21))
                        .foregroundStyle(selected.contains(media.id) ? palette.accent : palette.textSecondary)
                }
                preview(media)
                    .frame(width: 64, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.fileName)
                        .font(.subheadline)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(detail(media))
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .opacity(enabled ? 1 : 0.6)
        }
        .disabled(!enabled)
    }

    @ViewBuilder
    private func preview(_ media: FoundMedia) -> some View {
        let imageURL = media.kind == .image ? media.url : media.poster
        ZStack {
            palette.surfaceElevated
            if let imageURL {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
            if media.kind == .video {
                Image(systemName: "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
            }
        }
    }

    private func detail(_ media: FoundMedia) -> String {
        var parts = [media.kind == .video ? L10n.Library.filterVideos : L10n.Library.filterPhotos]
        if media.width > 0 { parts.append("\(media.width)×\(media.height)") }
        switch media.support {
        case .downloadable: break
        case .stream: parts.append(L10n.Browser.streamNotSupported)
        case .protectedOrBlob: parts.append(L10n.Browser.protectedNotSupported)
        }
        return parts.joined(separator: " · ")
    }

    private func save() {
        let chosen = downloadable.filter { selected.contains($0.id) }
        let folder = folderID
        let markFavorite = favorite
        let tab = self.tab
        Task {
            for media in chosen {
                await browser.download(media.url, suggestedName: media.fileName, from: tab, folderID: folder, favorite: markFavorite)
            }
        }
        dismiss()
    }
}
