import SwiftUI

struct BrowserSettingsView: View {
    @Environment(BrowserManager.self) private var browser
    @Environment(\.vaultPalette) private var palette
    @State private var confirm: ClearAction?
    @Environment(\.services) private var services

    private enum ClearAction: String, Identifiable {
        case history, cookies, cache
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var browser = browser
        List {
            Section {
                Picker(selection: $browser.searchEngine) {
                    ForEach(SearchEngine.allCases) { engine in Text(engine.title).tag(engine) }
                } label: {
                    SettingsRowLabel(symbol: "magnifyingglass", title: L10n.Browser.searchEngine, detail: nil)
                }
                VStack(alignment: .leading, spacing: 6) {
                    SettingsRowLabel(symbol: "house", title: L10n.Browser.homepage, detail: nil)
                    TextField(L10n.Browser.homepagePlaceholder, text: $browser.homepage)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(palette.textPrimary)
                        .padding(.leading, 38)
                }
                .padding(.vertical, 4)
                Toggle(isOn: $browser.saveHistory) {
                    SettingsRowLabel(symbol: "clock", title: L10n.Browser.saveHistory, detail: nil)
                }
            } footer: {
                Text(L10n.Browser.privateFooter)
            }
            .listRowBackground(palette.surface)

            Section {
                Button(role: .destructive) { confirm = .history } label: {
                    SettingsRowLabel(symbol: "clock.badge.xmark", title: L10n.Browser.clearHistory, detail: nil)
                }
                Button(role: .destructive) { confirm = .cookies } label: {
                    SettingsRowLabel(symbol: "trash", title: L10n.Browser.clearCookies, detail: nil)
                }
                Button(role: .destructive) { confirm = .cache } label: {
                    SettingsRowLabel(symbol: "internaldrive", title: L10n.Browser.clearCache, detail: nil)
                }
            }
            .listRowBackground(palette.surface)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Tabs.browser)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(L10n.Browser.clearConfirm, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            Button(L10n.Browser.clear, role: .destructive) {
                let action = confirm
                Task {
                    switch action {
                    case .history: browser.clearHistory()
                    case .cookies: await browser.clearCookies()
                    case .cache: await browser.clearCache()
                    case .none: break
                    }
                    services?.toasts.show(L10n.Browser.cleared)
                }
            }
        }
    }
}

struct PlayerSettingsView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        @Bindable var player = player
        List {
            Section {
                Picker(selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach(PlayerController.rates, id: \.self) { rate in
                        Text(verbatim: MediaPlayerView.rateLabel(rate)).tag(rate)
                    }
                } label: {
                    SettingsRowLabel(symbol: "speedometer", title: L10n.Player.defaultSpeed, detail: nil)
                }
                Picker(selection: $player.seekStep) {
                    Text(verbatim: "5 s").tag(5.0)
                    Text(verbatim: "10 s").tag(10.0)
                    Text(verbatim: "15 s").tag(15.0)
                    Text(verbatim: "30 s").tag(30.0)
                } label: {
                    SettingsRowLabel(symbol: "goforward", title: L10n.Player.seekStep, detail: nil)
                }
                Toggle(isOn: $player.resumePlayback) {
                    SettingsRowLabel(symbol: "bookmark", title: L10n.Player.rememberPosition, detail: nil)
                }
                Toggle(isOn: $player.autoplayNext) {
                    SettingsRowLabel(symbol: "forward.end", title: L10n.Player.autoplayNext, detail: nil)
                }
            } footer: {
                Text(L10n.Player.gesturesFooter)
            }
            .listRowBackground(palette.surface)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Player.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
