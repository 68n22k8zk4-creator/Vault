import SwiftUI

enum SelectionAction {
    case trash, move, favorite, hide, category, removeFromCategory, playlist
    case share, saveToFiles, saveToPhotos, zip
    case restore, deleteForever
}

/// Floating action bar shown instead of the tab bar while selecting.
struct SelectionToolbar: View {
    let count: Int
    let isTrash: Bool
    let allFavorite: Bool
    let allHidden: Bool
    let inCategory: Bool
    let perform: (SelectionAction) -> Void

    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            if isTrash {
                button(L10n.Trash.restore, "arrow.uturn.backward", .restore)
                button(L10n.Trash.deleteForever, "trash.slash", .deleteForever, destructive: true)
            } else {
                button(L10n.Actions.share, "square.and.arrow.up", .share)
                button(L10n.Actions.move, "folder", .move)
                button(allFavorite ? L10n.Actions.unfavorite : L10n.Actions.favorite,
                       allFavorite ? "heart.slash" : "heart", .favorite)
                button(L10n.Actions.delete, "trash", .trash, destructive: true)
                moreMenu
            }
        }
        .disabled(count == 0)
        .opacity(count == 0 ? 0.5 : 1)
        .padding(.horizontal, 6)
        .frame(height: 64)
        .background(GlassBackground(shape: Capsule()))
        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .padding(.horizontal, 16)
    }

    private func button(_ title: String, _ symbol: String, _ action: SelectionAction, destructive: Bool = false) -> some View {
        Button {
            Haptics.impact(.light)
            perform(action)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(destructive ? VaultPalette.danger : palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var moreMenu: some View {
        Menu {
            Button { perform(.hide) } label: {
                Label(allHidden ? L10n.Actions.unhide : L10n.Actions.hide, systemImage: allHidden ? "eye" : "eye.slash")
            }
            Button { perform(.category) } label: {
                Label(L10n.Actions.category, systemImage: "tag")
            }
            Button { perform(.playlist) } label: {
                Label(L10n.Playlists.addTo, systemImage: "music.note.list")
            }
            if inCategory {
                Button { perform(.removeFromCategory) } label: {
                    Label(L10n.Categories.removeFrom, systemImage: "tag.slash")
                }
            }
            Divider()
            Button { perform(.saveToPhotos) } label: {
                Label(L10n.Actions.saveToPhotos, systemImage: "photo.on.rectangle.angled")
            }
            Button { perform(.saveToFiles) } label: {
                Label(L10n.Actions.saveToFiles, systemImage: "folder.badge.plus")
            }
            Button { perform(.zip) } label: {
                Label(L10n.Actions.zip, systemImage: "doc.zipper")
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(L10n.Actions.more)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
    }
}
