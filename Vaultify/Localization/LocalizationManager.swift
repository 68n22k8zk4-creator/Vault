import Foundation
import Observation

/// Languages Vaultify ships with. Adding a language = add `xx.lproj/Localizable.strings` + one case here.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case ru, uk, en, cs, de, pl

    var id: String { rawValue }

    /// Name of the language written in that language (never translated).
    var nativeName: String {
        switch self {
        case .system: return "System"
        case .ru: return "Русский"
        case .uk: return "Українська"
        case .en: return "English"
        case .cs: return "Čeština"
        case .de: return "Deutsch"
        case .pl: return "Polski"
        }
    }

    static var concrete: [AppLanguage] { allCases.filter { $0 != .system } }
}

/// Resolves UI strings for the language chosen inside the app,
/// independently of the iPhone's system language.
@Observable
final class LocalizationManager {
    static let shared = LocalizationManager()

    private static let storageKey = "vaultify.language"

    private(set) var language: AppLanguage = .system

    /// The language actually used after resolving `.system`.
    private(set) var resolvedLanguage: AppLanguage = .en
    private(set) var bundle: Bundle = .main
    @ObservationIgnored private var fallbackBundle: Bundle = .main

    var locale: Locale { Locale(identifier: resolvedLanguage.rawValue) }

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey)
        language = stored.flatMap(AppLanguage.init(rawValue:)) ?? .system
        fallbackBundle = Self.bundle(for: .en) ?? .main
        reloadBundle()
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        guard newLanguage != language else { return }
        language = newLanguage
        UserDefaults.standard.set(newLanguage.rawValue, forKey: Self.storageKey)
        reloadBundle()
    }

    func string(_ key: String) -> String {
        let fallback = fallbackBundle.localizedString(forKey: key, value: key, table: nil)
        return bundle.localizedString(forKey: key, value: fallback, table: nil)
    }

    private func reloadBundle() {
        let target = language == .system ? Self.systemLanguage() : language
        resolvedLanguage = target
        bundle = Self.bundle(for: target) ?? fallbackBundle
    }

    private static func bundle(for language: AppLanguage) -> Bundle? {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }

    private static func systemLanguage() -> AppLanguage {
        for identifier in Locale.preferredLanguages {
            let code = String(identifier.prefix(2))
            if let match = AppLanguage(rawValue: code), match != .system {
                return match
            }
        }
        return .en
    }
}
