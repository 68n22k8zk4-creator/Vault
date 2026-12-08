import SwiftUI

// MARK: - Palette

/// Colors of one resolved theme. Views read it from the environment: `@Environment(\.vaultPalette)`.
struct VaultPalette {
    var background: Color
    var surface: Color
    var surfaceElevated: Color
    var textPrimary: Color
    var textSecondary: Color
    var hairline: Color
    var accent: Color
    var accentSoft: Color
    var colorScheme: ColorScheme
    /// When true, glass materials and glows are replaced with solid fills.
    var reduceEffects: Bool

    static let success = Color(hex: 0x1FBF8F)
    static let warning = Color(hex: 0xFFB020)
    static let danger = Color(hex: 0xFF4D7A)

    static let `default` = ThemeKind.darkPurple.palette(accent: .violet, systemScheme: .dark, reduceEffects: false)
}

private struct VaultPaletteKey: EnvironmentKey {
    static let defaultValue = VaultPalette.default
}

extension EnvironmentValues {
    var vaultPalette: VaultPalette {
        get { self[VaultPaletteKey.self] }
        set { self[VaultPaletteKey.self] = newValue }
    }
}

// MARK: - Themes

enum ThemeKind: String, CaseIterable, Identifiable {
    case darkPurple, pureBlack, midnightBlue, graphite, light, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .darkPurple: return L10n.Appearance.themeDarkPurple
        case .pureBlack: return L10n.Appearance.themePureBlack
        case .midnightBlue: return L10n.Appearance.themeMidnight
        case .graphite: return L10n.Appearance.themeGraphite
        case .light: return L10n.Appearance.themeLight
        case .system: return L10n.Appearance.themeSystem
        }
    }

    /// Fixed scheme for the theme, `nil` = follow iOS.
    var preferredScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .system: return nil
        default: return .dark
        }
    }

    func palette(accent: AccentOption, systemScheme: ColorScheme, reduceEffects: Bool) -> VaultPalette {
        let base: (bg: UInt32, surface: UInt32, elevated: UInt32, secondary: UInt32)
        var scheme: ColorScheme = .dark
        switch self {
        case .darkPurple: base = (0x080710, 0x151121, 0x1E1830, 0xA49BB8)
        case .pureBlack: base = (0x000000, 0x0E0E12, 0x18181E, 0x9C9AA6)
        case .midnightBlue: base = (0x070B18, 0x101830, 0x18223F, 0x98A3C0)
        case .graphite: base = (0x121214, 0x1C1C1F, 0x26262A, 0xA0A0A8)
        case .light:
            base = (0xF6F5FA, 0xFFFFFF, 0xFFFFFF, 0x6B6580)
            scheme = .light
        case .system:
            return (systemScheme == .light ? ThemeKind.light : ThemeKind.darkPurple)
                .palette(accent: accent, systemScheme: systemScheme, reduceEffects: reduceEffects)
        }
        let isLight = scheme == .light
        return VaultPalette(
            background: Color(hex: base.bg),
            surface: Color(hex: base.surface),
            surfaceElevated: Color(hex: base.elevated),
            textPrimary: isLight ? Color(hex: 0x14121C) : .white,
            textSecondary: Color(hex: base.secondary),
            hairline: isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.06),
            accent: accent.color,
            accentSoft: isLight ? accent.color : accent.softColor,
            colorScheme: scheme,
            reduceEffects: reduceEffects
        )
    }
}

enum AccentOption: String, CaseIterable, Identifiable {
    case violet, orchid, electric, emerald, amber, rose

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .violet: return Color(hex: 0x8B35FF)
        case .orchid: return Color(hex: 0xC04BFF)
        case .electric: return Color(hex: 0x3D7BFF)
        case .emerald: return Color(hex: 0x1FBF8F)
        case .amber: return Color(hex: 0xFFB020)
        case .rose: return Color(hex: 0xFF4D7A)
        }
    }

    var softColor: Color {
        switch self {
        case .violet: return Color(hex: 0xB46AFF)
        case .orchid: return Color(hex: 0xD98BFF)
        case .electric: return Color(hex: 0x7FA8FF)
        case .emerald: return Color(hex: 0x6FDDB8)
        case .amber: return Color(hex: 0xFFD07A)
        case .rose: return Color(hex: 0xFF8FA9)
        }
    }

    var title: String {
        switch self {
        case .violet: return L10n.Appearance.accentViolet
        case .orchid: return L10n.Appearance.accentOrchid
        case .electric: return L10n.Appearance.accentElectric
        case .emerald: return L10n.Appearance.accentEmerald
        case .amber: return L10n.Appearance.accentAmber
        case .rose: return L10n.Appearance.accentRose
        }
    }
}

enum InterfaceScale: String, CaseIterable, Identifiable {
    case compact, standard, large

    var id: String { rawValue }

    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .compact: return .medium
        case .standard: return .large
        case .large: return .xLarge
        }
    }

    var title: String {
        switch self {
        case .compact: return L10n.Appearance.scaleCompact
        case .standard: return L10n.Appearance.scaleStandard
        case .large: return L10n.Appearance.scaleLarge
        }
    }
}

// MARK: - Helpers

extension Color {
    /// Creates a color from a 0xRRGGBB value.
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

extension Font {
    /// Monospaced numerals for sizes, durations and counters.
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Large screen titles with tight tracking are applied via `.vaultLargeTitle()`.
    static let vaultLargeTitle = Font.largeTitle.weight(.bold)
}

extension View {
    func vaultLargeTitle(_ palette: VaultPalette) -> some View {
        font(.vaultLargeTitle)
            .tracking(-0.6)
            .foregroundStyle(palette.textPrimary)
    }
}
