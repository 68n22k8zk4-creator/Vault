import SwiftUI

/// Settings → Backup: create `.vlt` backups, restore or check them, see earlier backups.
struct BackupView: View {
    @Environment(\.services) private var services
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.vaultPalette) private var palette

    private enum Sheet: Identifiable {
        case folder, create, pickRestore, pickVerify, verify([URL])
        var id: String {
            switch self {
            case .folder: return "folder"
            case .create: return "create"
            case .pickRestore: return "pickRestore"
            case .pickVerify: return "pickVerify"
            case .verify: return "verify"
            }
        }
    }

    @State private var sheet: Sheet?

    var body: some View {
        if let backups = services?.backups {
            content(backups)
        }
    }

    private func content(_ backups: BackupManager) -> some View {
        @Bindable var backups = backups
        return List {
            Section {
                statusCard(backups)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                Button {
                    sheet = .create
                } label: {
                    SettingsRowLabel(symbol: "externaldrive.badge.plus", title: L10n.Backup.create, detail: nil)
                }
                .disabled(backups.isRunning)
                Button {
                    sheet = .folder
                } label: {
                    SettingsRowLabel(symbol: "folder", title: L10n.Backup.destination,
                                     detail: backups.destinationName ?? L10n.Backup.destinationAsk)
                }
                .contextMenu {
                    if backups.destinationName != nil {
                        Button(L10n.Backup.destinationReset, role: .destructive) { backups.clearDestination() }
                    }
                }
                Picker(selection: $backups.partSize) {
                    ForEach(BackupPartSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                } label: {
                    SettingsRowLabel(symbol: "square.split.2x1", title: L10n.Backup.partSize, detail: nil)
                }
                Toggle(isOn: $backups.includeHistory) {
                    SettingsRowLabel(symbol: "clock", title: L10n.Backup.includeHistory, detail: nil)
                }
                Toggle(isOn: $backups.verifyAfterCreate) {
                    SettingsRowLabel(symbol: "checkmark.seal", title: L10n.Backup.verifyAfter, detail: nil)
                }
            } header: {
                Text(L10n.Backup.createSection)
            } footer: {
                Text(L10n.Backup.createFooter)
            }
            .listRowBackground(palette.surface)

            Section {
                Button {
                    sheet = .pickRestore
                } label: {
                    SettingsRowLabel(symbol: "arrow.down.doc", title: L10n.Backup.restore, detail: nil)
                }
                Button {
                    sheet = .pickVerify
                } label: {
                    SettingsRowLabel(symbol: "checkmark.shield", title: L10n.Backup.verify, detail: nil)
                }
            } header: {
                Text(L10n.Backup.restoreSection)
            } footer: {
                Text(L10n.Backup.restoreFooter)
            }
            .listRowBackground(palette.surface)
            .disabled(backups.isRunning)

            let records = backups.records
            if !records.isEmpty {
                Section {
                    ForEach(records) { record in
                        recordRow(record)
                            .swipeActions {
                                Button(L10n.Actions.delete, role: .destructive) { backups.deleteRecord(record) }
                            }
                    }
                } header: {
                    Text(L10n.Backup.history)
                } footer: {
                    Text(L10n.Backup.historyFooter)
                        .padding(.bottom, TabBarMetrics.contentInset)
                }
                .listRowBackground(palette.surface)
            }
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Backup.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { backups.refreshReminder() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .folder:
                BackupFolderPicker { url in
                    self.sheet = nil
                    if let url { backups.setDestination(url) }
                }
                .ignoresSafeArea()
            case .create:
                CreateBackupSheet()
                    .presentationBackground(palette.background)
                    .interactiveDismissDisabled(backups.isRunning)
            case .pickRestore:
                BackupFilePicker { urls in
                    self.sheet = nil
                    if !urls.isEmpty { backups.pendingRestoreURLs = urls }
                }
                .ignoresSafeArea()
            case .pickVerify:
                BackupFilePicker { urls in
                    self.sheet = nil
                    if !urls.isEmpty {
                        Task { @MainActor in
                            // Let the picker finish dismissing before the next sheet.
                            try? await Task.sleep(for: .milliseconds(450))
                            self.sheet = .verify(urls)
                        }
                    }
                }
                .ignoresSafeArea()
            case .verify(let urls):
                VerifyBackupSheet(urls: urls)
                    .presentationBackground(palette.background)
                    .interactiveDismissDisabled(backups.isRunning)
            }
        }
    }

    private func statusCard(_ backups: BackupManager) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: backups.isReminderDue ? "exclamationmark.arrow.circlepath" : "lock.doc.fill")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(backups.isReminderDue ? VaultPalette.warning : palette.accentSoft)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(backups.lastBackupAt.map { L10n.Backup.lastBackup(Formatters.date($0, locale: localization.locale)) }
                     ?? L10n.Backup.neverBackedUp)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(backups.isReminderDue ? L10n.Backup.reminder(backups.newItemsSinceBackup) : L10n.Backup.explainer)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .vaultCard()
    }

    private func recordRow(_ record: BackupRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: record.verified ? "checkmark.seal.fill" : "doc")
                .foregroundStyle(record.verified ? VaultPalette.success : palette.textSecondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(Formatters.date(record.createdAt, locale: localization.locale))
                    .foregroundStyle(palette.textPrimary)
                Text(L10n.Backup.recordDetail(record.fileCount, Formatters.bytes(record.byteSize), record.partCount))
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                Text(record.destinationName)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Create

private struct CreateBackupSheet: View {
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var repeated = ""
    @State private var outcome: BackupManager.Outcome?
    @State private var exporting = false
    @State private var started = false
    @State private var exportingPart: BackupManager.PendingPart?
    @State private var sharingPart: BackupManager.PendingPart?
    @State private var partShared = false

    private var minimum: Int { BackupManager.minimumPasswordLength }
    private var isValid: Bool { password.count >= minimum && password == repeated }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let backups = services?.backups {
                        if let part = backups.pendingPart {
                            partPanel(part, backups: backups)
                        } else if let job = backups.job {
                            BackupProgressPanel(job: job) { backups.cancel() }
                                .frame(maxWidth: .infinity)
                        } else if let outcome {
                            done(outcome)
                        } else {
                            form(backups)
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Backup.create)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if services?.backups.isRunning != true {
                        Button(outcome == nil ? L10n.Common.cancel : L10n.Common.done) { close() }
                    }
                }
            }
        }
        .sheet(item: $exportingPart) { part in
            DocumentExportPicker(urls: [part.url], asCopy: false) { saved in
                exportingPart = nil
                if saved { services?.backups.partSaved() }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $sharingPart) { part in
            ShareSheet(items: [part.url]) {
                sharingPart = nil
                partShared = true
            }
        }
        .sheet(isPresented: $exporting) {
            DocumentExportPicker(urls: outcome?.urls ?? [], asCopy: outcome?.lowSpace != true) { _ in
                exporting = false
                services?.backups.finishExport()
                outcome?.urls = []
            }
            .ignoresSafeArea()
        }
    }

    private func form(_ backups: BackupManager) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.Backup.passwordTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.Backup.passwordExplainer(minimum))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            BackupPasswordField(title: L10n.Backup.password, text: $password)
            BackupPasswordField(title: L10n.Backup.repeatPassword, text: $repeated)
            if !repeated.isEmpty && password != repeated {
                Text(L10n.Backup.passwordsDiffer)
                    .font(.footnote)
                    .foregroundStyle(VaultPalette.danger)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label(backups.destinationName.map { L10n.Backup.writesTo($0) } ?? L10n.Backup.writesToFiles,
                      systemImage: "folder")
                Label(backups.partSize.title, systemImage: "square.split.2x1")
                Label(L10n.Backup.warningPassword, systemImage: "exclamationmark.triangle")
            }
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
            .padding(.top, 4)

            Button(L10n.Backup.start) {
                started = true
                Task {
                    let result = await backups.createBackup(password: password)
                    password = ""
                    repeated = ""
                    outcome = result
                    if result == nil { started = false }
                    if result?.needsExport == true {
                        try? await Task.sleep(for: .milliseconds(300))
                        exporting = true
                    }
                }
            }
            .buttonStyle(.vaultPrimary)
            .disabled(!isValid || started)
            .padding(.top, 8)
        }
    }

    /// Low-space mode: one finished part at a time leaves the iPhone before the next is written.
    private func partPanel(_ part: BackupManager.PendingPart, backups: BackupManager) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.checkmark")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(L10n.Backup.partReady(part.number))
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.Backup.partReadyMessage)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.Backup.savePartToFiles) { exportingPart = part }
                .buttonStyle(.vaultPrimary)
            Button(L10n.Backup.sendPartToApp) {
                partShared = false
                sharingPart = part
            }
            .buttonStyle(.vaultSecondary)
            if partShared {
                Button(L10n.Backup.partSentContinue) {
                    partShared = false
                    backups.partSaved()
                }
                .buttonStyle(.vaultSecondary)
            }
            Button(L10n.Backup.cancelBackup, role: .destructive) { backups.cancel() }
                .font(.footnote)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private func done(_ outcome: BackupManager.Outcome) -> some View {
        VStack(spacing: 14) {
            Image(systemName: outcome.verified ? "checkmark.seal.fill" : "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(VaultPalette.success)
            Text(L10n.Backup.created)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.Backup.recordDetail(outcome.record.fileCount, Formatters.bytes(outcome.record.byteSize),
                                          outcome.record.partCount))
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(outcome.verified ? L10n.Backup.verifiedNote : L10n.Backup.notVerifiedNote)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            if outcome.lowSpace {
                Text(L10n.Backup.lowSpaceDoneNote)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if outcome.record.partCount > 1 {
                Text(L10n.Backup.partsNote)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if outcome.needsExport && !outcome.urls.isEmpty {
                Button(L10n.Backup.saveToFiles) { exporting = true }
                    .buttonStyle(.vaultPrimary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
    }

    private func close() {
        if outcome?.needsExport == true {
            services?.backups.finishExport()
        }
        dismiss()
    }
}

// MARK: - Verify

private struct VerifyBackupSheet: View {
    let urls: [URL]
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var result: Bool?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if let backups = services?.backups {
                    if let job = backups.job {
                        BackupProgressPanel(job: job) { backups.cancel() }
                            .frame(maxWidth: .infinity)
                    } else if let result {
                        VStack(spacing: 12) {
                            Image(systemName: result ? "checkmark.seal.fill" : "xmark.octagon.fill")
                                .font(.system(size: 54))
                                .foregroundStyle(result ? VaultPalette.success : VaultPalette.danger)
                            Text(result ? L10n.Backup.verifyOK : L10n.Backup.verifyFailed)
                                .font(.headline)
                                .foregroundStyle(palette.textPrimary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    } else {
                        Text(L10n.Backup.verifyExplainer)
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        BackupPasswordField(title: L10n.Backup.password, text: $password)
                        Button(L10n.Backup.verify) {
                            Task {
                                result = await backups.verify(urls: urls, password: password)
                                password = ""
                            }
                        }
                        .buttonStyle(.vaultPrimary)
                        .disabled(password.isEmpty)
                    }
                }
                Spacer()
            }
            .padding(20)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Backup.verify)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if services?.backups.isRunning != true {
                        Button(result == nil ? L10n.Common.cancel : L10n.Common.done) { dismiss() }
                    }
                }
            }
        }
    }
}
