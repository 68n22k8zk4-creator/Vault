import Foundation

// Strings added in stage 6 (backups, storage, duplicates).
extension L10n {
    enum Backup {
        static var title: String { tr("bk.title") }
        static var explainer: String { tr("bk.explainer") }
        static func lastBackup(_ a0: String) -> String { tr("bk.last", a0) }
        static var neverBackedUp: String { tr("bk.never") }
        static func reminder(_ a0: Int) -> String { tr("bk.reminder", a0) }
        static var reminderBadge: String { tr("bk.reminder_badge") }
        static var createSection: String { tr("bk.create_section") }
        static var create: String { tr("bk.create") }
        static var destination: String { tr("bk.destination") }
        static var destinationAsk: String { tr("bk.destination_ask") }
        static var destinationReset: String { tr("bk.destination_reset") }
        static var partSize: String { tr("bk.part_size") }
        static var part2GB: String { tr("bk.part_2") }
        static var part4GB: String { tr("bk.part_4") }
        static var part10GB: String { tr("bk.part_10") }
        static var partNone: String { tr("bk.part_none") }
        static var includeHistory: String { tr("bk.include_history") }
        static var verifyAfter: String { tr("bk.verify_after") }
        static var createFooter: String { tr("bk.create_footer") }
        static var restoreSection: String { tr("bk.restore_section") }
        static var restore: String { tr("bk.restore") }
        static var verify: String { tr("bk.verify") }
        static var restoreFooter: String { tr("bk.restore_footer") }
        static var history: String { tr("bk.history") }
        static var historyFooter: String { tr("bk.history_footer") }
        static func recordDetail(_ a0: Int, _ a1: String, _ a2: Int) -> String { tr("bk.record_detail", a0, a1, a2) }
        static var savedToFiles: String { tr("bk.saved_to_files") }
        static var passwordTitle: String { tr("bk.password_title") }
        static func passwordExplainer(_ a0: Int) -> String { tr("bk.password_explainer", a0) }
        static var password: String { tr("bk.password") }
        static var repeatPassword: String { tr("bk.repeat_password") }
        static var passwordsDiffer: String { tr("bk.passwords_differ") }
        static var showPassword: String { tr("bk.show_password") }
        static var hidePassword: String { tr("bk.hide_password") }
        static func writesTo(_ a0: String) -> String { tr("bk.writes_to", a0) }
        static var writesToFiles: String { tr("bk.writes_to_files") }
        static var warningPassword: String { tr("bk.warning_password") }
        static var start: String { tr("bk.start") }
        static var created: String { tr("bk.created") }
        static var verifiedNote: String { tr("bk.verified_note") }
        static var notVerifiedNote: String { tr("bk.not_verified_note") }
        static var partsNote: String { tr("bk.parts_note") }
        static var saveToFiles: String { tr("bk.save_to_files") }
        static var keepOpen: String { tr("bk.keep_open") }
        static var phasePreparing: String { tr("bk.phase_preparing") }
        static var phaseWriting: String { tr("bk.phase_writing") }
        static var phaseVerifying: String { tr("bk.phase_verifying") }
        static var phaseUnpacking: String { tr("bk.phase_unpacking") }
        static var phaseApplying: String { tr("bk.phase_applying") }
        static var cancelled: String { tr("bk.cancelled") }
        static var errorDestination: String { tr("bk.error_destination") }
        static var restorePasswordTitle: String { tr("bk.restore_password_title") }
        static func selectedParts(_ a0: Int) -> String { tr("bk.selected_parts", a0) }
        static var open: String { tr("bk.open") }
        static func summaryItems(_ a0: Int, _ a1: Int) -> String { tr("bk.summary_items", a0, a1) }
        static func summaryVersion(_ a0: String) -> String { tr("bk.summary_version", a0) }
        static var modeTitle: String { tr("bk.mode_title") }
        static var modeMerge: String { tr("bk.mode_merge") }
        static var modeMergeDetail: String { tr("bk.mode_merge_detail") }
        static var modeReplace: String { tr("bk.mode_replace") }
        static var modeReplaceDetail: String { tr("bk.mode_replace_detail") }
        static func spaceNeeded(_ a0: String) -> String { tr("bk.space_needed", a0) }
        static var startRestore: String { tr("bk.start_restore") }
        static var replaceConfirmTitle: String { tr("bk.replace_confirm_title") }
        static var replaceConfirmMessage: String { tr("bk.replace_confirm_message") }
        static var replaceConfirm: String { tr("bk.replace_confirm") }
        static var restoredNote: String { tr("bk.restored_note") }
        static var verifyExplainer: String { tr("bk.verify_explainer") }
        static var verifyOK: String { tr("bk.verify_ok") }
        static var verifyFailed: String { tr("bk.verify_failed") }
        static var errorNotBackup: String { tr("bk.err_not_backup") }
        static var errorNewerFormat: String { tr("bk.err_newer") }
        static var errorWrongPassword: String { tr("bk.err_password") }
        static func errorMissingParts(_ a0: String) -> String { tr("bk.err_missing", a0) }
        static var errorMixed: String { tr("bk.err_mixed") }
        static func errorDamaged(_ a0: String) -> String { tr("bk.err_damaged", a0) }
        static var errorTruncated: String { tr("bk.err_truncated") }
        static func restored(_ a0: Int) -> String { tr("bk.restored", a0) }
    }

    enum StorageInfo {
        static var title: String { tr("stor.title") }
        static var inVault: String { tr("stor.in_vault") }
        static var photos: String { tr("stor.photos") }
        static var videos: String { tr("stor.videos") }
        static var gifs: String { tr("stor.gifs") }
        static var documents: String { tr("stor.documents") }
        static var service: String { tr("stor.service") }
        static var deviceFree: String { tr("stor.device_free") }
        static var statistics: String { tr("stor.statistics") }
        static var favorites: String { tr("stor.favorites") }
        static var hidden: String { tr("stor.hidden") }
        static var folders: String { tr("stor.folders") }
        static var categories: String { tr("stor.categories") }
        static var playlists: String { tr("stor.playlists") }
        static var tools: String { tr("stor.tools") }
        static var toolsFooter: String { tr("stor.tools_footer") }
        static var regenerateThumbnails: String { tr("stor.regen_thumbs") }
        static var checkIntegrity: String { tr("stor.check_integrity") }
        static var integrityClean: String { tr("stor.integrity_clean") }
        static func orphans(_ a0: Int, _ a1: String) -> String { tr("stor.orphans", a0, a1) }
        static func missingFiles(_ a0: Int) -> String { tr("stor.missing", a0) }
        static var removeOrphansTitle: String { tr("stor.remove_orphans_title") }
        static var removeOrphansMessage: String { tr("stor.remove_orphans_message") }
        static var missingTitle: String { tr("stor.missing_title") }
        static var missingMessage: String { tr("stor.missing_message") }
        static var moveToTrash: String { tr("stor.move_to_trash") }
        static var clearTemporary: String { tr("stor.clear_temp") }
        static var clearTemporaryMessage: String { tr("stor.clear_temp_message") }
        static var clear: String { tr("stor.clear") }
        static func thumbnailsDone(_ a0: Int) -> String { tr("stor.thumbs_done", a0) }
    }

    enum Duplicates {
        static var title: String { tr("dup.title") }
        static var introTitle: String { tr("dup.intro_title") }
        static var introMessage: String { tr("dup.intro_message") }
        static var scan: String { tr("dup.scan") }
        static var scanning: String { tr("dup.scanning") }
        static var noneTitle: String { tr("dup.none_title") }
        static var noneMessage: String { tr("dup.none_message") }
        static func summary(_ a0: Int) -> String { tr("dup.summary", a0) }
        static func canFree(_ a0: String) -> String { tr("dup.can_free", a0) }
        static var cleanAll: String { tr("dup.clean_all") }
        static var exact: String { tr("dup.exact") }
        static var similar: String { tr("dup.similar") }
        static var keep: String { tr("dup.keep") }
        static var keepOne: String { tr("dup.keep_one") }
        static func groupDetail(_ a0: Int, _ a1: String) -> String { tr("dup.group_detail", a0, a1) }
        static var moveToTrash: String { tr("dup.move_to_trash") }
        static var trashNote: String { tr("dup.trash_note") }
        static var footer: String { tr("dup.footer") }
        static func trashCopiesTitle(_ a0: Int) -> String { tr("dup.trash_copies_title", a0) }
    }
}
