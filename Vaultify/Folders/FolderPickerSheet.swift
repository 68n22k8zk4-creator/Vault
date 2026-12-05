import SwiftUI
import SwiftData

/// Choose a destination folder (tree). "No folder" = library root.
struct FolderPickerSheet: View {
    let title: String
    /// When moving a folder, it and its subfolders cannot be chosen.
    let excluding: Folder?
    let onPick: (Folder?) -> Void

    @Query(sort: \Folder.name) private var folders: [Folder]
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(SecurityManager.self) private var security
    @State private var showNewFolder = false

    private struct Row: Identifiable {
        let folder: Folder
        let depth: Int
        var id: UUID { folder.id }
    }

    private var rows: [Row] {
        var result: [Row] = []
        func visit(_ folder: Folder, depth: Int) {
            if let excluding, folder.id == excluding.id { return }
            if folder.isHidden && !security.hiddenRevealed { return }
            result.append(Row(folder: folder, depth: depth))
            for child in folder.children.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                visit(child, depth: depth + 1)
            }
        }
        for root in folders where root.parent == nil {
            visit(root, depth: 0)
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    pick(nil)
                } label: {
                    Label(L10n.Folders.noFolder, systemImage: "square.grid.2x2")
                        .foregroundStyle(palette.textPrimary)
                }
                .listRowBackground(palette.surface)
                ForEach(rows) { row in
                    Button {
                        pick(row.folder)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color(hexString: row.folder.colorHex))
                            Text(row.folder.name)
                                .foregroundStyle(palette.textPrimary)
                        }
                        .padding(.leading, CGFloat(row.depth) * 18)
                    }
                    .listRowBackground(palette.surface)
                }
            }
            .vaultListStyle(palette)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showNewFolder = true } label: { Image(systemName: "folder.badge.plus") }
                        .accessibilityLabel(L10n.AddMenu.createFolder)
                }
            }
            .sheet(isPresented: $showNewFolder) {
                FolderEditorSheet(mode: .create(parent: nil))
            }
        }
    }

    private func pick(_ folder: Folder?) {
        Haptics.selection()
        onPick(folder)
        dismiss()
    }
}
