import SwiftUI

/// Create or edit a folder: name + color.
struct FolderEditorSheet: View {
    enum Mode {
        case create(parent: Folder?)
        case edit(Folder)
    }

    let mode: Mode
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var colorHex = TagColors.all[0]
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.Folders.namePlaceholder, text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                .listRowBackground(palette.surface)
                Section(L10n.Folders.color) {
                    ColorSwatchRow(selection: $colorHex)
                }
                .listRowBackground(palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(isEditing ? L10n.Folders.edit : L10n.AddMenu.createFolder)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done, action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if case .edit(let folder) = mode {
                name = folder.name
                colorHex = folder.colorHex
            }
            focused = true
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private func save() {
        guard let services, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        switch mode {
        case .create(let parent):
            services.repository.createFolder(name: name, colorHex: colorHex, parent: parent)
            services.toasts.show(L10n.Folders.created)
        case .edit(let folder):
            services.repository.update(folder, name: name, colorHex: colorHex)
        }
        dismiss()
    }
}

struct ColorSwatchRow: View {
    @Binding var selection: String
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TagColors.all, id: \.self) { hex in
                Button {
                    Haptics.selection()
                    selection = hex
                } label: {
                    ZStack {
                        Circle().fill(Color(hexString: hex)).frame(width: 28, height: 28)
                        if selection == hex {
                            Circle().strokeBorder(palette.textPrimary, lineWidth: 2).frame(width: 38, height: 38)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
