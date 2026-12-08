import SwiftUI
import UniformTypeIdentifiers

/// Metadata: format, resolution, size, duration, frame rate, codec, dates, folder, categories, checksum.
struct MediaInfoSheet: View {
    let item: MediaItem
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var showRename = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(L10n.Info.name, item.name)
                    row(L10n.Info.format, formatName)
                    if item.width > 0 { row(L10n.Info.resolution, "\(item.width) × \(item.height)") }
                    row(L10n.Info.size, Formatters.bytes(item.byteSize))
                    if item.kind == .video {
                        row(L10n.Info.duration, Formatters.duration(item.duration))
                        if item.frameRate > 0 { row(L10n.Info.frameRate, String(format: "%.2f fps", item.frameRate)) }
                        if let codec = item.codec { row(L10n.Info.codec, codec) }
                    }
                }
                .listRowBackground(palette.surface)
                Section {
                    row(L10n.Info.created, Formatters.date(item.createdAt, locale: locale))
                    row(L10n.Info.imported, Formatters.date(item.importedAt, locale: locale))
                    row(L10n.Info.folder, item.folder?.name ?? L10n.Folders.noFolder)
                    if !item.categories.isEmpty {
                        row(L10n.Categories.title, item.categories.map(\.name).sorted().joined(separator: ", "))
                    }
                }
                .listRowBackground(palette.surface)
                Section {
                    row(L10n.Info.checksum, String(item.sha256.prefix(16)) + "…")
                } footer: {
                    Text(L10n.Info.encryptedNote)
                }
                .listRowBackground(palette.surface)
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Viewer.info)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Common.done) { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.Info.rename) {
                        newName = item.name
                        showRename = true
                    }
                }
            }
            .alert(L10n.Info.rename, isPresented: $showRename) {
                TextField(L10n.Info.name, text: $newName)
                Button(L10n.Common.cancel, role: .cancel) {}
                Button(L10n.Common.done) { services?.repository.rename(item, to: newName) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var formatName: String {
        let type = UTType(item.uti)
        let ext = type?.preferredFilenameExtension?.uppercased() ?? (item.name as NSString).pathExtension.uppercased()
        return type?.localizedDescription.map { "\($0) (\(ext))" } ?? ext
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(palette.textSecondary)
            Spacer(minLength: 16)
            Text(value)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.subheadline)
    }
}
