import SwiftUI

/// Folder tile: cover (chosen item or a mosaic of the 4 latest), color mark, name, count · size.
struct FolderCard: View {
    let folder: Folder
    var compact = false
    @Environment(\.vaultPalette) private var palette
    @Environment(\.services) private var services

    var body: some View {
        // Reading the counter makes the card refresh after changes; the numbers themselves are cached.
        let _ = services?.repository.changes.value
        let stats: (count: Int, bytes: Int64) = services?.repository.stats(for: folder) ?? (count: 0, bytes: 0)
        VStack(alignment: .leading, spacing: 0) {
            // A square frame that ignores the images' own sizes; the cover fills it and is cut to it.
            // (Before, the mosaic took the pictures' sizes and spilled over neighbouring cards.)
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { cover }
                .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: compact ? 12 : 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if folder.isLocked || folder.isHidden {
                        Image(systemName: folder.isLocked ? "lock.fill" : "eye.slash.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Circle().fill(.black.opacity(0.45)))
                            .padding(6)
                    }
                }
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hexString: folder.colorHex))
                    .frame(width: 8, height: 8)
                Text(folder.name)
                    .font(compact ? .footnote.weight(.semibold) : .subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
            }
            .padding(.top, 8)
            if !compact {
                Text(verbatim: "\(stats.count) · \(Formatters.bytes(stats.bytes))")
                    .font(.mono(12))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var cover: some View {
        let items = services?.repository.coverItems(for: folder) ?? []
        if items.isEmpty {
            ZStack {
                palette.surface
                Image(systemName: "folder")
                    .font(.system(size: compact ? 24 : 32, weight: .light))
                    .foregroundStyle(Color(hexString: folder.colorHex))
            }
        } else if items.count < 4 {
            tile(items[0])
        } else {
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    tile(items[0])
                    tile(items[1])
                }
                HStack(spacing: 2) {
                    tile(items[2])
                    tile(items[3])
                }
            }
        }
    }

    /// Takes exactly the space it is given, whatever the picture's size.
    private func tile(_ item: MediaItem) -> some View {
        Color.clear
            .overlay { MediaThumbnail(item: item) }
            .clipped()
    }
}

/// Horizontal strip of subfolders shown at the top of a folder.
struct SubfolderStrip: View {
    let folder: Folder
    @Environment(\.vaultPalette) private var palette
    @Environment(SecurityManager.self) private var security

    var body: some View {
        let children = folder.children.filter { !$0.isHidden || security.hiddenRevealed }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !children.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(children, id: \.id) { child in
                        NavigationLink {
                            FolderDetailView(folder: child)
                        } label: {
                            FolderCard(folder: child, compact: true)
                                .frame(width: 96)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 16)
        }
    }
}

/// A folder's content screen.
struct FolderDetailView: View {
    let folder: Folder

    var body: some View {
        MediaCollectionView(scope: .folder(folder.id), title: folder.name, folder: folder)
    }
}
