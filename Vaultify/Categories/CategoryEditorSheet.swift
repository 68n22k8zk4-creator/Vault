import SwiftUI

/// Create (category == nil) or edit a category: name, icon, color.
struct CategoryEditorSheet: View {
    let category: MediaCategory?
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = CategoryEditorSheet.symbols[0]
    @State private var colorHex = TagColors.all[1]
    @FocusState private var focused: Bool

    static let symbols = ["tag", "heart", "star", "sparkles", "flame", "car", "airplane", "camera",
                          "person", "pawprint", "leaf", "music.note", "gamecontroller", "moon", "sun.max", "gift"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.Categories.namePlaceholder, text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                .listRowBackground(palette.surface)
                Section(L10n.Categories.icon) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(Self.symbols, id: \.self) { name in
                            Button {
                                Haptics.selection()
                                symbol = name
                            } label: {
                                Image(systemName: name)
                                    .font(.system(size: 17))
                                    .foregroundStyle(symbol == name ? Color.white : palette.textPrimary)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(symbol == name ? Color(hexString: colorHex) : palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(palette.surface)
                Section(L10n.Folders.color) {
                    ColorSwatchRow(selection: $colorHex)
                }
                .listRowBackground(palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(category == nil ? L10n.AddMenu.createCategory : L10n.Categories.edit)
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
        .presentationDetents([.large])
        .onAppear {
            if let category {
                name = category.name
                symbol = category.symbol
                colorHex = category.colorHex
            }
            focused = true
        }
    }

    private func save() {
        guard let services, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let category {
            services.repository.update(category, name: name, symbol: symbol, colorHex: colorHex)
        } else {
            services.repository.createCategory(name: name, symbol: symbol, colorHex: colorHex)
            services.toasts.show(L10n.Categories.created)
        }
        dismiss()
    }
}
