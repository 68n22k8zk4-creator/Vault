import SwiftUI
import SwiftData

/// Toggle categories for the selected items. One file can be in many categories; it is stored once.
struct CategoryPickerSheet: View {
    let items: [MediaItem]
    @Query(sort: \MediaCategory.name) private var categories: [MediaCategory]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false
    @State private var refresh = 0

    var body: some View {
        NavigationStack {
            List {
                if categories.isEmpty {
                    Text(L10n.Categories.noneYet)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                }
                ForEach(categories, id: \.id) { category in
                    Button {
                        toggle(category)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: category.symbol)
                                .foregroundStyle(Color(hexString: category.colorHex))
                                .frame(width: 26)
                            Text(category.name).foregroundStyle(palette.textPrimary)
                            Spacer()
                            Image(systemName: stateSymbol(category))
                                .foregroundStyle(palette.accentSoft)
                        }
                    }
                    .listRowBackground(palette.surface)
                }
            }
            .id(refresh)
            .vaultListStyle(palette)
            .navigationTitle(L10n.Actions.category)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showEditor = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(L10n.AddMenu.createCategory)
                }
            }
            .sheet(isPresented: $showEditor) {
                CategoryEditorSheet(category: nil)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func count(_ category: MediaCategory) -> Int {
        items.filter { item in item.categories.contains { $0.id == category.id } }.count
    }

    private func stateSymbol(_ category: MediaCategory) -> String {
        let inCount = count(category)
        if inCount == 0 { return "circle" }
        if inCount == items.count { return "checkmark.circle.fill" }
        return "minus.circle.fill"
    }

    private func toggle(_ category: MediaCategory) {
        Haptics.selection()
        if count(category) == items.count {
            services?.repository.remove(category, from: items)
        } else {
            services?.repository.add(category, to: items)
        }
        refresh += 1
    }
}
