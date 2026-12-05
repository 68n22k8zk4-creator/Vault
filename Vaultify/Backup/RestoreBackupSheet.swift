import SwiftUI

/// Password → what's inside → merge or replace → progress → result.
/// Nothing in the vault changes until the whole backup has been read and verified.
struct RestoreBackupSheet: View {
    let urls: [URL]
    @Environment(\.services) private var services
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var summary: BackupSummary?
    @State private var error: String?
    @State private var isChecking = false
    @State private var mode: RestoreMode = .merge
    @State private var confirmReplace = false
    @State private var restored: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let backups = services?.backups {
                        if let job = backups.job {
                            BackupProgressPanel(job: job) { backups.cancel() }
                                .frame(maxWidth: .infinity)
                        } else if let restored {
                            finished(restored)
                        } else if let summary {
                            details(summary, backups: backups)
                        } else {
                            unlock(backups)
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Backup.restore)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if services?.backups.isRunning != true {
                        Button(restored == nil ? L10n.Common.cancel : L10n.Common.done) { dismiss() }
                    }
                }
            }
            .confirmationDialog(L10n.Backup.replaceConfirmTitle, isPresented: $confirmReplace, titleVisibility: .visible) {
                Button(L10n.Backup.replaceConfirm, role: .destructive) { start(.replace) }
            } message: {
                Text(L10n.Backup.replaceConfirmMessage)
            }
        }
    }

    private func unlock(_ backups: BackupManager) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.Backup.restorePasswordTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.Backup.selectedParts(urls.count))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            BackupPasswordField(title: L10n.Backup.password, text: $password)
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(VaultPalette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Task { await check(backups) }
            } label: {
                if isChecking { ProgressView() } else { Text(L10n.Backup.open) }
            }
            .buttonStyle(.vaultPrimary)
            .disabled(password.isEmpty || isChecking)
        }
    }

    private func details(_ summary: BackupSummary, backups: BackupManager) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                infoRow("calendar", Formatters.date(summary.createdAt, locale: localization.locale))
                infoRow("photo.stack", L10n.Backup.summaryItems(summary.itemCount, summary.folderCount))
                infoRow("internaldrive", Formatters.bytes(summary.plainBytes))
                infoRow("app.badge", L10n.Backup.summaryVersion(summary.appVersion))
                if summary.includesHistory {
                    infoRow("clock", L10n.Backup.includeHistory)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .vaultCard()

            Text(L10n.Backup.modeTitle)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            modeOption(.merge, symbol: "plus.square.on.square", title: L10n.Backup.modeMerge, detail: L10n.Backup.modeMergeDetail)
            modeOption(.replace, symbol: "arrow.triangle.2.circlepath", title: L10n.Backup.modeReplace,
                       detail: L10n.Backup.modeReplaceDetail)

            Text(L10n.Backup.spaceNeeded(Formatters.bytes(summary.plainBytes)))
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)

            Button(L10n.Backup.startRestore) {
                if mode == .replace { confirmReplace = true } else { start(.merge) }
            }
            .buttonStyle(.vaultPrimary)
        }
    }

    private func modeOption(_ option: RestoreMode, symbol: String, title: String, detail: String) -> some View {
        Button {
            Haptics.selection()
            mode = option
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(option == .replace ? VaultPalette.warning : palette.accentSoft)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: mode == option ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(mode == option ? palette.accent : palette.textSecondary.opacity(0.5))
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(mode == option ? palette.accent.opacity(0.6) : palette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func infoRow(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(palette.accentSoft)
                .frame(width: 22)
            Text(text)
                .foregroundStyle(palette.textPrimary)
        }
        .font(.subheadline)
    }

    private func finished(_ count: Int) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(VaultPalette.success)
            Text(L10n.Backup.restored(count))
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text(L10n.Backup.restoredNote)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func check(_ backups: BackupManager) async {
        isChecking = true
        error = nil
        defer { isChecking = false }
        do {
            summary = try await backups.inspect(urls: urls, password: password)
        } catch {
            self.error = error.localizedDescription
            Haptics.error()
        }
    }

    private func start(_ chosen: RestoreMode) {
        guard let backups = services?.backups, let summary else { return }
        Task {
            if let count = await backups.restore(urls: urls, password: password, mode: chosen,
                                                 expectedBytes: summary.plainBytes) {
                password = ""
                restored = count
            }
        }
    }
}
