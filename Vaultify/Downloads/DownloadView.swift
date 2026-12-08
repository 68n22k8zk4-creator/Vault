import SwiftUI
import SwiftData

/// Download manager: progress, pause/resume, cancel, remove, default folder.
struct DownloadView: View {
    @Query(sort: \DownloadRecord.createdAt, order: .reverse) private var records: [DownloadRecord]
    @Query(sort: \Folder.name) private var folders: [Folder]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var showCompleted = false
    @State private var showFolderPicker = false
    @State private var defaultFolderID: UUID?

    private var active: [DownloadRecord] {
        records.filter { [DownloadState.queued, .running, .paused, .failed].contains($0.state) }
    }

    private var finished: [DownloadRecord] {
        records.filter { $0.state == .completed || $0.state == .cancelled }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(selection: $showCompleted) {
                        Text(L10n.Downloads.active(active.count)).tag(false)
                        Text(L10n.Downloads.completed(finished.count)).tag(true)
                    } label: { EmptyView() }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                let list = showCompleted ? finished : active
                if list.isEmpty {
                    Text(showCompleted ? L10n.Downloads.noneCompleted : L10n.Downloads.noneActive)
                        .foregroundStyle(palette.textSecondary)
                        .listRowBackground(palette.surface)
                }
                ForEach(list, id: \.id) { record in
                    row(record)
                        .listRowBackground(palette.surface)
                        .swipeActions {
                            Button(role: .destructive) { services?.downloads.remove(record) } label: {
                                Label(L10n.Actions.delete, systemImage: "trash")
                            }
                        }
                }

                Section {
                    Button { showFolderPicker = true } label: {
                        HStack {
                            SettingsRowLabel(symbol: "folder", title: L10n.Downloads.defaultFolder, detail: nil)
                            Spacer()
                            Text(folders.first { $0.id == defaultFolderID }?.name ?? L10n.Folders.noFolder)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    if showCompleted && !finished.isEmpty {
                        Button(role: .destructive) { services?.downloads.clearFinished() } label: {
                            SettingsRowLabel(symbol: "trash", title: L10n.Downloads.clearFinished, detail: nil)
                        }
                    }
                } footer: {
                    Text(L10n.Downloads.footer)
                }
                .listRowBackground(palette.surface)
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Downloads.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L10n.Common.done) { dismiss() } }
            }
            .sheet(isPresented: $showFolderPicker) {
                FolderPickerSheet(title: L10n.Downloads.defaultFolder, excluding: nil) { folder in
                    defaultFolderID = folder?.id
                    services?.downloads.defaultFolderID = folder?.id
                }
            }
            .onAppear { defaultFolderID = services?.downloads.defaultFolderID }
        }
    }

    private func row(_ record: DownloadRecord) -> some View {
        let live = services?.downloads.progress[record.id]
        return HStack(spacing: 12) {
            Image(systemName: symbol(for: record))
                .font(.system(size: 20))
                .foregroundStyle(record.state == .failed ? VaultPalette.danger : palette.accentSoft)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(record.fileName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                if record.state == .running || record.state == .paused, let live {
                    ProgressView(value: live.fraction)
                        .tint(palette.accent)
                    Text(verbatim: "\(Formatters.bytes(live.received)) / \(live.expected > 0 ? Formatters.bytes(live.expected) : "—")")
                        .font(.mono(11))
                        .foregroundStyle(palette.textSecondary)
                } else {
                    Text(status(record))
                        .font(.caption)
                        .foregroundStyle(record.state == .completed ? VaultPalette.success : palette.textSecondary)
                }
            }
            Spacer(minLength: 8)
            controls(record)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func controls(_ record: DownloadRecord) -> some View {
        switch record.state {
        case .running, .queued:
            HStack(spacing: 14) {
                iconButton("pause.fill", L10n.Downloads.pause) { services?.downloads.pause(record) }
                iconButton("xmark", L10n.Common.cancel) { services?.downloads.cancel(record) }
            }
        case .paused, .failed:
            HStack(spacing: 14) {
                iconButton("arrow.clockwise", L10n.Downloads.resume) { services?.downloads.resume(record) }
                iconButton("xmark", L10n.Common.cancel) { services?.downloads.cancel(record) }
            }
        case .completed, .cancelled:
            EmptyView()
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(palette.surfaceElevated))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func symbol(for record: DownloadRecord) -> String {
        switch record.state {
        case .queued, .running: return "arrow.down.circle"
        case .paused: return "pause.circle"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle"
        case .cancelled: return "xmark.circle"
        }
    }

    private func status(_ record: DownloadRecord) -> String {
        switch record.state {
        case .queued: return L10n.Downloads.queued
        case .running: return L10n.Downloads.running
        case .paused: return L10n.Downloads.paused
        case .failed: return L10n.Downloads.failedShort
        case .cancelled: return L10n.Downloads.cancelled
        case .completed:
            return record.mediaItemID == nil ? L10n.Downloads.waitingForUnlock : L10n.Downloads.inVault(Formatters.bytes(record.receivedBytes))
        }
    }
}
