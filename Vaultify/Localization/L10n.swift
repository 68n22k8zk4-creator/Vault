import Foundation

/// Typed access to every user-facing string. No UI text is written directly in views.
enum L10n {
    static func tr(_ key: String) -> String {
        LocalizationManager.shared.string(key)
    }

    static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        let format = LocalizationManager.shared.string(key)
        return String(format: format, locale: LocalizationManager.shared.locale, arguments: arguments)
    }

    enum Common {
        static var ok: String { tr("common.ok") }
        static var done: String { tr("common.done") }
        static var cancel: String { tr("common.cancel") }
        static var next: String { tr("common.next") }
        static var skip: String { tr("common.skip") }
        static var failed: String { tr("common.failed") }
        static var pending: String { tr("common.pending") }
        static var soon: String { tr("common.soon") }
        static var systemLanguage: String { tr("common.system_language") }
    }

    enum Tabs {
        static var gallery: String { tr("tabs.gallery") }
        static var folders: String { tr("tabs.folders") }
        static var add: String { tr("tabs.add") }
        static var browser: String { tr("tabs.browser") }
        static var settings: String { tr("tabs.settings") }
    }

    enum Empty {
        static var galleryTitle: String { tr("empty.gallery.title") }
        static var galleryMessage: String { tr("empty.gallery.message") }
        static var foldersTitle: String { tr("empty.folders.title") }
        static var foldersMessage: String { tr("empty.folders.message") }
        static var browserTitle: String { tr("empty.browser.title") }
        static var browserMessage: String { tr("empty.browser.message") }
        static func files(_ count: Int) -> String { tr("empty.files_count", count) }
    }

    enum AddMenu {
        static var title: String { tr("add.title") }
        static var importPhotos: String { tr("add.import_photos") }
        static var importVideos: String { tr("add.import_videos") }
        static var importFiles: String { tr("add.import_files") }
        static var createFolder: String { tr("add.create_folder") }
        static var createCategory: String { tr("add.create_category") }
        static var createArchive: String { tr("add.create_archive") }
        static var importBackup: String { tr("add.import_backup") }
    }

    enum Lock {
        static var enterPIN: String { tr("lock.enter_pin") }
        static var biometricReason: String { tr("lock.biometric_reason") }
        static func attemptsLeft(_ count: Int) -> String { tr("lock.attempts_left", count) }
        static func lockedOut(_ time: String) -> String { tr("lock.locked_out", time) }
        static var forgot: String { tr("lock.forgot") }
        static var forgotTitle: String { tr("lock.forgot.title") }
        static var forgotMessage: String { tr("lock.forgot.message") }
        static var deleteDigit: String { tr("lock.delete_digit") }
        static var unlocking: String { tr("lock.unlocking") }
    }

    enum Onboarding {
        static var tagline: String { tr("onb.tagline") }
        static var pointPrivacy: String { tr("onb.point.privacy") }
        static var pointOffline: String { tr("onb.point.offline") }
        static var pointBackup: String { tr("onb.point.backup") }
        static var start: String { tr("onb.start") }
        static var createPIN: String { tr("onb.create_pin") }
        static var createPINHint: String { tr("onb.create_pin.hint") }
        static var confirmPIN: String { tr("onb.confirm_pin") }
        static var mismatch: String { tr("onb.mismatch") }
        static func biometricsTitle(_ kind: String) -> String { tr("onb.biometrics.title", kind) }
        static var biometricsMessage: String { tr("onb.biometrics.message") }
        static func enable(_ kind: String) -> String { tr("onb.biometrics.enable", kind) }
        static var notNow: String { tr("onb.not_now") }
        static var backupTitle: String { tr("onb.backup.title") }
        static var backupMessage: String { tr("onb.backup.message") }
        static var finish: String { tr("onb.finish") }
        static var creatingVault: String { tr("onb.creating") }
    }

    enum Settings {
        static var title: String { tr("settings.title") }
        static var security: String { tr("settings.security") }
        static var appearance: String { tr("settings.appearance") }
        static var language: String { tr("settings.language") }
        static var storage: String { tr("settings.storage") }
        static var about: String { tr("settings.about") }
        static var diagnostics: String { tr("settings.diagnostics") }
        static var version: String { tr("settings.version") }
        static var lockNow: String { tr("settings.lock_now") }
        static var excludeFromBackup: String { tr("settings.exclude_backup") }
        static var excludeFromBackupFooter: String { tr("settings.exclude_backup.footer") }
        static var privacyFooter: String { tr("settings.privacy_footer") }
    }

    enum Security {
        static var autoLock: String { tr("security.auto_lock") }
        static var lockImmediately: String { tr("security.lock_immediately") }
        static func lockSeconds(_ value: Int) -> String { tr("security.lock_seconds", value) }
        static func lockMinutes(_ value: Int) -> String { tr("security.lock_minutes", value) }
        static func useBiometrics(_ kind: String) -> String { tr("security.use_biometrics", kind) }
        static var biometricsUnavailable: String { tr("security.biometrics_unavailable") }
        static var changePIN: String { tr("security.change_pin") }
        static var currentPIN: String { tr("security.current_pin") }
        static var newPIN: String { tr("security.new_pin") }
        static var repeatPIN: String { tr("security.repeat_pin") }
        static var pinChanged: String { tr("security.pin_changed") }
        static var footer: String { tr("security.footer") }
        static var usePassword: String { tr("security.use_password") }
        static var passwordPlaceholder: String { tr("security.password_placeholder") }
        static func passwordHint(_ minimum: Int) -> String { tr("security.password_hint", minimum) }
        static var pinKind: String { tr("security.pin_kind") }
        static var passwordKind: String { tr("security.password_kind") }
    }

    enum Appearance {
        static var theme: String { tr("appearance.theme") }
        static var accent: String { tr("appearance.accent") }
        static var motion: String { tr("appearance.motion") }
        static var scale: String { tr("appearance.scale") }
        static var reduceEffects: String { tr("appearance.reduce_effects") }
        static var reduceEffectsFooter: String { tr("appearance.reduce_effects.footer") }
        static var themeDarkPurple: String { tr("appearance.theme.dark_purple") }
        static var themePureBlack: String { tr("appearance.theme.pure_black") }
        static var themeMidnight: String { tr("appearance.theme.midnight") }
        static var themeGraphite: String { tr("appearance.theme.graphite") }
        static var themeLight: String { tr("appearance.theme.light") }
        static var themeSystem: String { tr("appearance.theme.system") }
        static var accentViolet: String { tr("appearance.accent.violet") }
        static var accentOrchid: String { tr("appearance.accent.orchid") }
        static var accentElectric: String { tr("appearance.accent.electric") }
        static var accentEmerald: String { tr("appearance.accent.emerald") }
        static var accentAmber: String { tr("appearance.accent.amber") }
        static var accentRose: String { tr("appearance.accent.rose") }
        static var scaleCompact: String { tr("appearance.scale.compact") }
        static var scaleStandard: String { tr("appearance.scale.standard") }
        static var scaleLarge: String { tr("appearance.scale.large") }
    }

    enum Errors {
        static func storage(_ detail: String) -> String { tr("error.storage", detail) }
        static func database(_ detail: String) -> String { tr("error.database", detail) }
        static var keystoreMissing: String { tr("error.keystore_missing") }
        static var keystoreCorrupted: String { tr("error.keystore_corrupted") }
        static var wrongPIN: String { tr("error.wrong_pin") }
        static var vaultLocked: String { tr("error.vault_locked") }
        static func crypto(_ detail: String) -> String { tr("error.crypto", detail) }
        static var fileCorrupted: String { tr("error.file_corrupted") }
        static var unsupportedFormat: String { tr("error.unsupported_format") }
        static func insufficientSpace(_ needed: String, _ available: String) -> String { tr("error.insufficient_space", needed, available) }
        static var startupTitle: String { tr("error.startup.title") }
        static var startupHint: String { tr("error.startup.hint") }
    }

    enum Diagnostics {
        static var title: String { tr("diag.title") }
        static var subtitle: String { tr("diag.subtitle") }
        static var sectionBuild: String { tr("diag.section.build") }
        static var sectionChecks: String { tr("diag.section.checks") }
        static var version: String { tr("diag.version") }
        static var bundleID: String { tr("diag.bundle_id") }
        static var system: String { tr("diag.system") }
        static var freeSpace: String { tr("diag.free_space") }
        static var runChecks: String { tr("diag.run_checks") }
        static var checkStorage: String { tr("diag.check.storage") }
        static var checkAES: String { tr("diag.check.aes") }
        static var checkVEF: String { tr("diag.check.vef") }
        static var checkPBKDF2: String { tr("diag.check.pbkdf2") }
        static var checkKDFSpeed: String { tr("diag.check.kdf_speed") }
        static var checkDatabase: String { tr("diag.check.database") }
        static var checkBiometrics: String { tr("diag.check.biometrics") }
        static var biometricsReason: String { tr("diag.biometrics.reason") }
        static var biometryNone: String { tr("diag.biometry.none") }
        static var footer: String { tr("diag.footer") }

        static func milliseconds(_ value: Int) -> String { tr("diag.milliseconds", value) }
    }
}
