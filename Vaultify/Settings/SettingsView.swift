import SwiftUI

struct SettingsView: View {
    @Environment(SecurityManager.self) private var security
    @Environment(ThemeManager.self) private var theme
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette

    @State private var excludeFromBackup = true
    @State private var reauth: ReauthTarget?
    @State private var trashDays = 30

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: Binding(
                        get: { security.privateViewing },
                        set: { enable in
                            if enable { security.setPrivateViewing(true) } else { reauth = .settings }
                        }
                    )) {
                        HStack(spacing: 12) {
                            Image(systemName: "eye.slash.circle.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(palette.accentSoft)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Protection.privateViewing)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L10n.Protection.privateViewingHint)
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(palette.surface)

                Section {
                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        row("lock.shield", L10n.Settings.security, detail: security.autoLock.title)
                    }
                    Button {
                        Haptics.impact(.medium)
                        security.lock()
                    } label: {
                        row("lock", L10n.Settings.lockNow, detail: nil)
                    }
                }
                .listRowBackground(palette.surface)

                Section {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        row("paintpalette", L10n.Settings.appearance, detail: theme.theme.title)
                    }
                    NavigationLink {
                        LanguageSettingsView()
                    } label: {
                        row("globe", L10n.Settings.language, detail: languageName)
                    }
                }
                .listRowBackground(palette.surface)

                Section {
                    NavigationLink {
                        BrowserSettingsView()
                    } label: {
                        row("safari", L10n.Tabs.browser, detail: nil)
                    }
                    NavigationLink {
                        PlayerSettingsView()
                    } label: {
                        row("play.rectangle", L10n.Player.title, detail: nil)
                    }
                    NavigationLink {
                        PlaylistsView()
                    } label: {
                        row("music.note.list", L10n.Playlists.title, detail: nil)
                    }
                }
                .listRowBackground(palette.surface)

                Section {
                    NavigationLink {
                        BackupView()
                    } label: {
                        HStack {
                            row("externaldrive", L10n.Backup.title, detail: nil)
                            if services?.backups.isReminderDue == true {
                                Spacer()
                                Circle().fill(VaultPalette.warning).frame(width: 8, height: 8)
                            }
                        }
                    }
                    NavigationLink {
                        StorageView()
                    } label: {
                        row("chart.pie", L10n.StorageInfo.title, detail: nil)
                    }
                    NavigationLink {
                        MediaCollectionView(scope: .trash, title: L10n.Trash.title)
                    } label: {
                        row("trash", L10n.Trash.title, detail: nil)
                    }
                    Picker(selection: $trashDays) {
                        Text(L10n.Trash.retentionDays(7)).tag(7)
                        Text(L10n.Trash.retentionDays(30)).tag(30)
                        Text(L10n.Trash.retentionNever).tag(0)
                    } label: {
                        row("clock.arrow.circlepath", L10n.Trash.autoClean, detail: nil)
                    }
                    .onChange(of: trashDays) { _, value in
                        services?.repository.trashRetentionDays = value
                    }
                    Toggle(isOn: $excludeFromBackup) {
                        row("icloud.slash", L10n.Settings.excludeFromBackup, detail: nil)
                    }
                    .onChange(of: excludeFromBackup) { _, value in
                        services?.storage.excludeFromDeviceBackup = value
                    }
                } header: {
                    Text(L10n.Settings.storage)
                } footer: {
                    Text(L10n.Settings.excludeFromBackupFooter)
                }
                .listRowBackground(palette.surface)

                Section {
                    Toggle(isOn: Binding(
                        get: { services?.importer.deleteOriginalsFromPhotos ?? false },
                        set: { services?.importer.deleteOriginalsFromPhotos = $0 }
                    )) {
                        row("photo.badge.checkmark", L10n.Import.deleteOriginalsSetting, detail: nil)
                    }
                } header: {
                    Text(L10n.Import.sectionTitle)
                } footer: {
                    Text(L10n.Import.deleteOriginalsFooter)
                }
                .listRowBackground(palette.surface)

                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        row("stethoscope", L10n.Settings.diagnostics, detail: nil)
                    }
                    HStack {
                        row("info.circle", L10n.Settings.version, detail: nil)
                        Spacer()
                        Text(Bundle.main.versionString)
                            .font(.mono(14))
                            .foregroundStyle(palette.textSecondary)
                    }
                } header: {
                    Text(L10n.Settings.about)
                } footer: {
                    Text(L10n.Settings.privacyFooter)
                        .padding(.bottom, TabBarMetrics.contentInset)
                }
                .listRowBackground(palette.surface)
            }
            .vaultListStyle(palette)
            .sheet(item: $reauth) { target in
                ReauthSheet(target: target) { security.setPrivateViewing(false) }
            }
            .navigationTitle(L10n.Settings.title)
            .onAppear {
                excludeFromBackup = services?.storage.excludeFromDeviceBackup ?? true
                trashDays = services?.repository.trashRetentionDays ?? 30
            }
        }
    }

    private var languageName: String {
        localization.language == .system ? L10n.Common.systemLanguage : localization.language.nativeName
    }

    private func row(_ symbol: String, _ title: String, detail: String?) -> some View {
        SettingsRowLabel(symbol: symbol, title: title, detail: detail)
    }
}

struct SettingsRowLabel: View {
    let symbol: String
    let title: String
    let detail: String?
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(palette.accentSoft)
                .frame(width: 26)
            Text(title)
                .foregroundStyle(palette.textPrimary)
            if let detail {
                Spacer(minLength: 8)
                Text(detail)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

extension View {
    /// Grouped list on the theme background with surface-colored rows.
    func vaultListStyle(_ palette: VaultPalette) -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .environment(\.defaultMinListRowHeight, 50)
    }
}

extension Bundle {
    var versionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
