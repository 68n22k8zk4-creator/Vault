import SwiftUI

/// Actions behind the central "+" button.
struct AddMenuSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.vaultPalette) private var palette

    private enum Action {
        case flow(AddFlow)
        case archive
        case unavailable
    }

    private struct Item: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let action: Action
    }

    private var items: [Item] {
        [
            Item(id: "photos", symbol: "photo.on.rectangle", title: L10n.AddMenu.importPhotos, action: .flow(.importPhotos)),
            Item(id: "videos", symbol: "video", title: L10n.AddMenu.importVideos, action: .flow(.importVideos)),
            Item(id: "library", symbol: "photo.stack", title: L10n.LibraryImport.titleLibrary, action: .flow(.importLibrary)),
            Item(id: "hidden", symbol: "eye.slash", title: L10n.LibraryImport.titleHidden, action: .flow(.importHidden)),
            Item(id: "files", symbol: "doc", title: L10n.AddMenu.importFiles, action: .flow(.importFiles)),
            Item(id: "folder", symbol: "folder.badge.plus", title: L10n.AddMenu.createFolder, action: .flow(.newFolder)),
            Item(id: "category", symbol: "tag", title: L10n.AddMenu.createCategory, action: .flow(.newCategory)),
            Item(id: "archive", symbol: "doc.zipper", title: L10n.AddMenu.createArchive, action: .archive),
            Item(id: "backup", symbol: "arrow.down.doc", title: L10n.AddMenu.importBackup, action: .flow(.restoreBackup))
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.AddMenu.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Rectangle().fill(palette.hairline).frame(height: 1).padding(.leading, 60)
                        }
                        row(item)
                    }
                }
                .vaultCard()
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(palette.background.ignoresSafeArea())
    }

    private func row(_ item: Item) -> some View {
        let available: Bool
        if case .unavailable = item.action { available = false } else { available = true }
        return Button {
            Haptics.selection()
            switch item.action {
            case .flow(let flow): router.queue(flow)
            case .archive: router.requestArchiveSelection()
            case .unavailable: break
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: item.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(palette.accentSoft)
                    .frame(width: 30)
                Text(item.title)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if available {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                } else {
                    Text(L10n.Common.soon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(palette.textPrimary.opacity(0.06)))
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.55)
    }
}
