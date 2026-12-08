import Foundation

// Strings added in stage 8 (browser long-press save, Photos originals, gallery duplicates).

extension L10n.Browser {
    static var saveToVault: String { L10n.tr("br.save_to_vault") }
    static var saveToFolder: String { L10n.tr("br.save_to_folder") }
    static func defaultFolder(_ a0: String) -> String { L10n.tr("br.default_folder", a0) }
    static var openImage: String { L10n.tr("br.open_image") }
    static var openVideo: String { L10n.tr("br.open_video") }
    static var openLinkNewTab: String { L10n.tr("br.open_link_tab") }
    static var copyImageLink: String { L10n.tr("br.copy_image_link") }
    static var linkCopied: String { L10n.tr("br.link_copied") }
    static var pressedImage: String { L10n.tr("br.pressed_image") }
    static var pressedGIF: String { L10n.tr("br.pressed_gif") }
    static var pressedVideo: String { L10n.tr("br.pressed_video") }
}

extension L10n.Import {
    static var sectionTitle: String { L10n.tr("imp.section") }
    static var deleteOriginalsSetting: String { L10n.tr("imp.delete_originals") }
    static var deleteOriginalsFooter: String { L10n.tr("imp.delete_originals_footer") }
    static func originalsPartlyDeleted(_ a0: Int, _ a1: Int) -> String { L10n.tr("imp.originals_partly", a0, a1) }
    static var originalsKept: String { L10n.tr("imp.originals_kept") }
    static var originalsNoAccess: String { L10n.tr("imp.originals_no_access") }
    static var originalsFailed: String { L10n.tr("imp.originals_failed") }
    static func originalsDeleted(_ a0: Int) -> String { L10n.tr("imp.originals_deleted", a0) }
}

extension L10n.Duplicates {
    static func tapToCompare(_ a0: Int) -> String { L10n.tr("dup.tap_compare", a0) }
    static var badgeCopy: String { L10n.tr("dup.badge_copy") }
    static var badgeSimilar: String { L10n.tr("dup.badge_similar") }
    static var original: String { L10n.tr("dup.original") }
    static var compareTitle: String { L10n.tr("dup.compare_title") }
    static var similarNote: String { L10n.tr("dup.similar_note") }
    static var deleteQuestion: String { L10n.tr("dup.delete_question") }
    static var no: String { L10n.tr("dup.no") }
    static var yesDelete: String { L10n.tr("dup.yes_delete") }
    static var deleteOriginalInstead: String { L10n.tr("dup.delete_original") }
    static var movedToTrash: String { L10n.tr("dup.moved_to_trash") }
}

extension L10n.Backup {
    static var noSpaceAtAll: String { L10n.tr("bk.no_space_at_all") }
    static func partReady(_ a0: Int) -> String { L10n.tr("bk.part_ready", a0) }
    static var partReadyMessage: String { L10n.tr("bk.part_ready_message") }
    static var savePartToFiles: String { L10n.tr("bk.save_part_files") }
    static var sendPartToApp: String { L10n.tr("bk.send_part_app") }
    static var partSentContinue: String { L10n.tr("bk.part_sent_continue") }
    static var cancelBackup: String { L10n.tr("bk.cancel_backup") }
    static var lowSpaceDoneNote: String { L10n.tr("bk.low_space_done") }
}
