import SwiftUI
import SwiftData

struct BookmarksView: View {
    @Query(sort: \Bookmark.sortOrder) private var bookmarks: [Bookmark]
    @Environment(BrowserManager.self) private var browser
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false
    @State private var newTitle = ""
    @State private var newURL = ""

    var body: some View {
        NavigationStack {
            List {
                if bookmarks.isEmpty {
                    Text(L10n.Browser.noBookmarks)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                }
                ForEach(bookmarks, id: \.id) { bookmark in
                    Button {
                        browser.open(bookmark.urlString)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            SiteIcon(urlString: bookmark.urlString, size: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(bookmark.title).foregroundStyle(palette.textPrimary).lineLimit(1)
                                Text(bookmark.urlString).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            if bookmark.isQuickAccess {
                                Image(systemName: "star.fill").font(.caption).foregroundStyle(palette.accentSoft)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            services?.repository.context.delete(bookmark)
                            services?.repository.save()
                        } label: { Label(L10n.Actions.delete, systemImage: "trash") }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            bookmark.isQuickAccess.toggle()
                            services?.repository.save()
                        } label: {
                            Label(L10n.Browser.quickAccess, systemImage: bookmark.isQuickAccess ? "star.slash" : "star")
                        }
                        .tint(palette.accent)
                    }
                    .listRowBackground(palette.surface)
                }
                .onMove { from, to in
                    var ordered = bookmarks
                    ordered.move(fromOffsets: from, toOffset: to)
                    for (index, bookmark) in ordered.enumerated() { bookmark.sortOrder = index }
                    services?.repository.save()
                }
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Browser.bookmarks)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L10n.Common.done) { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(L10n.Browser.addBookmark)
                }
            }
            .alert(L10n.Browser.addBookmark, isPresented: $showAdd) {
                TextField(L10n.Browser.bookmarkTitle, text: $newTitle)
                TextField(L10n.Browser.addressPlaceholder, text: $newURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Button(L10n.Common.cancel, role: .cancel) {}
                Button(L10n.Common.done) { addBookmark() }
            }
        }
    }

    private func addBookmark() {
        guard let services, let url = BrowserManager.url(from: newURL) else { return }
        let title = newTitle.isEmpty ? (url.host ?? url.absoluteString) : newTitle
        services.repository.context.insert(Bookmark(title: title, urlString: url.absoluteString, isQuickAccess: true,
                                                    sortOrder: bookmarks.count))
        services.repository.save()
        newTitle = ""
        newURL = ""
    }
}
