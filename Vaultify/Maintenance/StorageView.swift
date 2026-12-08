import SwiftUI

/// Settings → Storage: where the space goes, counts, and repair tools.
struct StorageView: View {
    @Environment(\.services) private var services
    @Environment(ImportService.self) private var importer
    @Environment(\.vaultPalette) private var palette

    @State private var report: StorageReport?
    @State private var integrity: IntegrityReport?
    @State private var busy: String?
    @State private var thumbnailProgress: (Int, Int)?
    @State private var confirm: Confirmation?

    private enum Confirmation: Identifiable {
        case clearTemp, emptyTrash, removeOrphans, trashMissing
        var id: Self { self }
    }

    var body: some View {
        List {
            Section {
                if let report {
                    usageCard(report)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowBackground(Color.clear)
                }
            }

            if let report {
                Section {
                    countRow("photo", L10n.StorageInfo.photos, report.photoCount)
                    countRow("video", L10n.StorageInfo.videos, report.videoCount)
                    countRow("photo.stack", L10n.StorageInfo.gifs, report.gifCount)
                    countRow("doc", L10n.StorageInfo.documents, report.documentCount)
                    countRow("heart", L10n.StorageInfo.favorites, report.favoriteCount)
                    countRow("eye.slash", L10n.StorageInfo.hidden, report.hiddenCount)
                    countRow("folder", L10n.StorageInfo.folders, report.folderCount)
                    countRow("tag", L10n.StorageInfo.categories, report.categoryCount)
                    countRow("music.note.list", L10n.StorageInfo.playlists, report.playlistCount)
                    HStack {
                        SettingsRowLabel(symbol: "trash", title: L10n.Trash.title, detail: nil)
                        Spacer()
                        Text("\(report.trashCount) · \(Formatters.bytes(report.trashBytes))")
                            .font(.mono(14))
                            .foregroundStyle(palette.textSecondary)
                    }
                } header: {
                    Text(L10n.StorageInfo.statistics)
                }
                .listRowBackground(palette.surface)
            }

            Section {
                NavigationLink {
                    DuplicatesView()
                } label: {
                    SettingsRowLabel(symbol: "square.on.square", title: L10n.Duplicates.title, detail: nil)
                }
                tool("thumbnail-regenerate", symbol: "photo.badge.arrow.down", title: L10n.StorageInfo.regenerateThumbnails) {
                    await regenerateThumbnails()
                }
                tool("integrity", symbol: "checkmark.shield", title: L10n.StorageInfo.checkIntegrity) {
                    integrity = await services?.maintenance.integrityScan()
                }
                if let integrity {
                    integrityResult(integrity)
                }
                Button {
                    confirm = .clearTemp
                } label: {
                    SettingsRowLabel(symbol: "wind", title: L10n.StorageInfo.clearTemporary, detail: nil)
                }
                Button(role: .destructive) {
                    confirm = .emptyTrash
                } label: {
                    SettingsRowLabel(symbol: "trash.slash", title: L10n.Trash.empty, detail: nil)
                }
                .disabled((report?.trashCount ?? 0) == 0)
            } header: {
                Text(L10n.StorageInfo.tools)
            } footer: {
                Text(L10n.StorageInfo.toolsFooter)
                    .padding(.bottom, TabBarMetrics.contentInset)
            }
            .listRowBackground(palette.surface)
            .disabled(busy != nil || importer.progress != nil)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.StorageInfo.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .refreshable { await refresh() }
        .alert(item: $confirm) { confirmation in
            alert(for: confirmation)
        }
    }

    // MARK: - Pieces

    private func usageCard(_ report: StorageReport) -> some View {
        let segments: [(String, Int64, Color)] = [
            (L10n.StorageInfo.photos, report.photos, palette.accent),
            (L10n.StorageInfo.videos, report.videos, palette.accentSoft),
            (L10n.StorageInfo.documents, report.documents, VaultPalette.success),
            (L10n.StorageInfo.service, report.thumbnails + report.database + report.other, palette.textSecondary)
        ]
        let total = max(report.vaultTotal, 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(Formatters.bytes(report.vaultTotal))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                Text(L10n.StorageInfo.inVault)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
            }
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        if segment.1 > 0 {
                            Rectangle()
                                .fill(segment.2)
                                .frame(width: max(3, proxy.size.width * CGFloat(Double(segment.1) / Double(total))))
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            .background(Capsule().fill(palette.surfaceElevated))
            VStack(spacing: 8) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    HStack(spacing: 8) {
                        Circle().fill(segment.2).frame(width: 8, height: 8)
                        Text(segment.0).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text(Formatters.bytes(segment.1))
                            .font(.mono(13))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .font(.subheadline)
                }
            }
            if let free = report.free {
                Divider().overlay(palette.hairline)
                HStack {
                    Text(L10n.StorageInfo.deviceFree).foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(Formatters.bytes(free)).font(.mono(13)).foregroundStyle(palette.textPrimary)
                }
                .font(.subheadline)
            }
        }
        .padding(18)
        .vaultCard()
    }

    private func countRow(_ symbol: String, _ title: String, _ count: Int) -> some View {
        HStack {
            SettingsRowLabel(symbol: symbol, title: title, detail: nil)
            Spacer()
            Text("\(count)")
                .font(.mono(14))
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func tool(_ id: String, symbol: String, title: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task {
                busy = id
                await action()
                busy = nil
                await refresh()
            }
        } label: {
            HStack {
                SettingsRowLabel(symbol: symbol, title: title, detail: nil)
                Spacer()
                if busy == id {
                    if id == "thumbnail-regenerate", let progress = thumbnailProgress, progress.1 > 0 {
                        Text("\(progress.0)/\(progress.1)")
                            .font(.mono(13))
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        ProgressView()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func integrityResult(_ integrity: IntegrityReport) -> some View {
        if integrity.isClean {
            Label(L10n.StorageInfo.integrityClean, systemImage: "checkmark.circle.fill")
                .foregroundStyle(VaultPalette.success)
                .font(.subheadline)
        } else {
            if !integrity.orphanFiles.isEmpty {
                Button {
                    confirm = .removeOrphans
                } label: {
                    Label(L10n.StorageInfo.orphans(integrity.orphanFiles.count, Formatters.bytes(integrity.orphanBytes)),
                          systemImage: "doc.badge.ellipsis")
                        .foregroundStyle(VaultPalette.warning)
                        .font(.subheadline)
                }
            }
            if !integrity.missingItemIDs.isEmpty {
                Button {
                    confirm = .trashMissing
                } label: {
                    Label(L10n.StorageInfo.missingFiles(integrity.missingItemIDs.count), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(VaultPalette.warning)
                        .font(.subheadline)
                }
            }
        }
    }

    private func alert(for confirmation: Confirmation) -> Alert {
        switch confirmation {
        case .clearTemp:
            return Alert(
                title: Text(L10n.StorageInfo.clearTemporary),
                message: Text(L10n.StorageInfo.clearTemporaryMessage),
                primaryButton: .default(Text(L10n.StorageInfo.clear)) {
                    services?.maintenance.clearTemporary()
                    Task { await refresh() }
                },
                secondaryButton: .cancel(Text(L10n.Common.cancel))
            )
        case .emptyTrash:
            return Alert(
                title: Text(L10n.Trash.emptyTitle),
                message: Text(L10n.Trash.emptyMessage),
                primaryButton: .destructive(Text(L10n.Trash.empty)) {
                    services?.repository.emptyTrash()
                    Task { await refresh() }
                },
                secondaryButton: .cancel(Text(L10n.Common.cancel))
            )
        case .removeOrphans:
            return Alert(
                title: Text(L10n.StorageInfo.removeOrphansTitle),
                message: Text(L10n.StorageInfo.removeOrphansMessage),
                primaryButton: .destructive(Text(L10n.Actions.delete)) {
                    if let integrity { services?.maintenance.removeOrphans(integrity) }
                    integrity = nil
                    Task { await refresh() }
                },
                secondaryButton: .cancel(Text(L10n.Common.cancel))
            )
        case .trashMissing:
            return Alert(
                title: Text(L10n.StorageInfo.missingTitle),
                message: Text(L10n.StorageInfo.missingMessage),
                primaryButton: .destructive(Text(L10n.StorageInfo.moveToTrash)) {
                    if let integrity { services?.maintenance.trashMissing(integrity) }
                    integrity = nil
                    Task { await refresh() }
                },
                secondaryButton: .cancel(Text(L10n.Common.cancel))
            )
        }
    }

    // MARK: - Actions

    private func refresh() async {
        report = await services?.maintenance.report()
    }

    private func regenerateThumbnails() async {
        guard let maintenance = services?.maintenance else { return }
        let fixed = await maintenance.regenerateThumbnails { done, total in
            thumbnailProgress = (done, total)
        }
        thumbnailProgress = nil
        services?.toasts.show(L10n.StorageInfo.thumbnailsDone(fixed), style: fixed > 0 ? .success : .info)
    }
}
