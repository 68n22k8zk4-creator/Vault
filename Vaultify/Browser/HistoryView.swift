import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(sort: \HistoryEntry.visitedAt, order: .reverse) private var entries: [HistoryEntry]
    @Environment(BrowserManager.self) private var browser
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var confirmClear = false

    private var filtered: [HistoryEntry] {
        guard !search.isEmpty else { return entries }
        return entries.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.urlString.localizedCaseInsensitiveContains(search) }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [HistoryEntry]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.visitedAt) }
        return grouped.keys.sorted(by: >).map { DayGroup(day: $0, items: grouped[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text(L10n.Browser.noHistory)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                }
                ForEach(groups) { group in
                    Section(group.day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(locale))) {
                        ForEach(group.items, id: \.id) { entry in
                            Button {
                                browser.open(entry.urlString)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.title.isEmpty ? entry.urlString : entry.title)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(entry.urlString)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    services?.repository.context.delete(entry)
                                    services?.repository.save()
                                } label: { Label(L10n.Actions.delete, systemImage: "trash") }
                            }
                        }
                    }
                    .listRowBackground(palette.surface)
                }
            }
            .vaultListStyle(palette)
            .searchable(text: $search)
            .navigationTitle(L10n.Browser.history)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L10n.Common.done) { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.Browser.clearHistory, role: .destructive) { confirmClear = true }
                        .disabled(entries.isEmpty)
                }
            }
            .confirmationDialog(L10n.Browser.clearHistoryConfirm, isPresented: $confirmClear, titleVisibility: .visible) {
                Button(L10n.Browser.clearHistory, role: .destructive) { browser.clearHistory() }
            }
        }
    }
}
