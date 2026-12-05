import SwiftUI
import Observation

/// Appearance settings: theme, accent, motion, scale, effects. Persisted in UserDefaults.
@Observable
final class ThemeManager {
    private enum Keys {
        static let theme = "vaultify.theme"
        static let accent = "vaultify.accent"
        static let motion = "vaultify.motion"
        static let scale = "vaultify.scale"
        static let reduceEffects = "vaultify.reduceEffects"
    }

    private let defaults = UserDefaults.standard

    var theme: ThemeKind = .darkPurple {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }

    var accent: AccentOption = .violet {
        didSet { defaults.set(accent.rawValue, forKey: Keys.accent) }
    }

    /// 0 = no animation, 1 = full.
    var motionIntensity: Double = 1 {
        didSet { defaults.set(motionIntensity, forKey: Keys.motion) }
    }

    var scale: InterfaceScale = .standard {
        didSet { defaults.set(scale.rawValue, forKey: Keys.scale) }
    }

    var reduceEffects: Bool = false {
        didSet { defaults.set(reduceEffects, forKey: Keys.reduceEffects) }
    }

    init() {
        theme = defaults.string(forKey: Keys.theme).flatMap(ThemeKind.init(rawValue:)) ?? .darkPurple
        accent = defaults.string(forKey: Keys.accent).flatMap(AccentOption.init(rawValue:)) ?? .violet
        motionIntensity = defaults.object(forKey: Keys.motion) as? Double ?? 1
        scale = defaults.string(forKey: Keys.scale).flatMap(InterfaceScale.init(rawValue:)) ?? .standard
        reduceEffects = defaults.bool(forKey: Keys.reduceEffects)
    }

    func palette(systemScheme: ColorScheme) -> VaultPalette {
        theme.palette(accent: accent, systemScheme: systemScheme, reduceEffects: reduceEffects)
    }

    /// The one spring used across the app, scaled by the user's motion setting.
    var spring: Animation? {
        guard motionIntensity > 0.01 else { return nil }
        return .spring(response: 0.22 + 0.13 * motionIntensity, dampingFraction: 0.86)
    }

    /// Snapshot of settings for backups (stage 6).
    var exportedSettings: [String: String] {
        [
            Keys.theme: theme.rawValue,
            Keys.accent: accent.rawValue,
            Keys.motion: String(motionIntensity),
            Keys.scale: scale.rawValue,
            Keys.reduceEffects: String(reduceEffects)
        ]
    }

    /// Current saved settings, readable without the app's live instance.
    static func storedSettings() -> [String: String] {
        ThemeManager().exportedSettings
    }

    /// Applies settings from a restored backup; unknown keys and invalid values are ignored.
    func apply(settings: [String: String]) {
        if let value = settings[Keys.theme].flatMap(ThemeKind.init(rawValue:)) { theme = value }
        if let value = settings[Keys.accent].flatMap(AccentOption.init(rawValue:)) { accent = value }
        if let value = settings[Keys.motion].flatMap({ Double($0) }), (0...1).contains(value) { motionIntensity = value }
        if let value = settings[Keys.scale].flatMap(InterfaceScale.init(rawValue:)) { scale = value }
        if let value = settings[Keys.reduceEffects].flatMap({ Bool($0) }) { reduceEffects = value }
    }
}
