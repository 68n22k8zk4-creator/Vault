import SwiftUI

struct LanguageSettingsView: View {
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        List {
            ForEach(AppLanguage.allCases) { language in
                Button {
                    Haptics.selection()
                    localization.setLanguage(language)
                } label: {
                    HStack {
                        Text(language == .system ? L10n.Common.systemLanguage : language.nativeName)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if localization.language == language {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(palette.accentSoft)
                        }
                    }
                }
            }
            .listRowBackground(palette.surface)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Settings.language)
        .navigationBarTitleDisplayMode(.inline)
    }
}
