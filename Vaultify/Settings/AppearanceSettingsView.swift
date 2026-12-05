import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        @Bindable var theme = theme
        List {
            Section(L10n.Appearance.theme) {
                ForEach(ThemeKind.allCases) { kind in
                    Button {
                        Haptics.selection()
                        theme.theme = kind
                    } label: {
                        HStack(spacing: 12) {
                            swatch(for: kind)
                            Text(kind.title).foregroundStyle(palette.textPrimary)
                            Spacer()
                            if theme.theme == kind {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(palette.accentSoft)
                            }
                        }
                    }
                }
            }
            .listRowBackground(palette.surface)

            Section(L10n.Appearance.accent) {
                HStack(spacing: 0) {
                    ForEach(AccentOption.allCases) { option in
                        Button {
                            Haptics.selection()
                            theme.accent = option
                        } label: {
                            ZStack {
                                Circle().fill(option.color).frame(width: 34, height: 34)
                                if theme.accent == option {
                                    Circle()
                                        .strokeBorder(palette.textPrimary, lineWidth: 2)
                                        .frame(width: 44, height: 44)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.title)
                        .accessibilityAddTraits(theme.accent == option ? .isSelected : [])
                    }
                }
            }
            .listRowBackground(palette.surface)

            Section(L10n.Appearance.motion) {
                HStack(spacing: 12) {
                    Image(systemName: "tortoise").foregroundStyle(palette.textSecondary)
                    Slider(value: $theme.motionIntensity, in: 0...1)
                    Image(systemName: "hare").foregroundStyle(palette.textSecondary)
                }
            }
            .listRowBackground(palette.surface)

            Section(L10n.Appearance.scale) {
                Picker(L10n.Appearance.scale, selection: $theme.scale) {
                    ForEach(InterfaceScale.allCases) { scale in
                        Text(scale.title).tag(scale)
                    }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(palette.surface)

            Section {
                Toggle(L10n.Appearance.reduceEffects, isOn: $theme.reduceEffects)
                    .foregroundStyle(palette.textPrimary)
            } footer: {
                Text(L10n.Appearance.reduceEffectsFooter)
            }
            .listRowBackground(palette.surface)
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Settings.appearance)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func swatch(for kind: ThemeKind) -> some View {
        let preview = kind.palette(accent: theme.accent, systemScheme: palette.colorScheme, reduceEffects: false)
        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(preview.background)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(palette.textPrimary.opacity(0.15), lineWidth: 1)
                )
            Circle().fill(preview.accent).frame(width: 9, height: 9).padding(5)
        }
        .frame(width: 30, height: 30)
    }
}
