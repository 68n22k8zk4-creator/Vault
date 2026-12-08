import Foundation

// Strings added in stage 9 (whole-gallery / hidden-album import, auto-sort).

extension L10n {
    enum AutoSort {
        static var title: String { L10n.tr("as.title") }
        static var explainer: String { L10n.tr("as.explainer") }
        static var photos: String { L10n.tr("as.photos") }
        static var videos: String { L10n.tr("as.videos") }
        static var adult: String { L10n.tr("as.adult") }
        static var screenshots: String { L10n.tr("as.screenshots") }
        static var selfies: String { L10n.tr("as.selfies") }
        static var people: String { L10n.tr("as.people") }
        static var animals: String { L10n.tr("as.animals") }
        static var food: String { L10n.tr("as.food") }
        static var nature: String { L10n.tr("as.nature") }
        static var documents: String { L10n.tr("as.documents") }
        static var vehicles: String { L10n.tr("as.vehicles") }
        static var other: String { L10n.tr("as.other") }
        static var sensitivity: String { L10n.tr("as.sensitivity") }
        static var sensitivityStrict: String { L10n.tr("as.sens_strict") }
        static var sensitivityNormal: String { L10n.tr("as.sens_normal") }
        static var sensitivityRelaxed: String { L10n.tr("as.sens_relaxed") }
        static var adultNote: String { L10n.tr("as.adult_note") }
        static var modelMissing: String { L10n.tr("as.model_missing") }
        static var resultTitle: String { L10n.tr("as.result_title") }
        static var adultHiddenNote: String { L10n.tr("as.adult_hidden_note") }
    }

    enum LibraryImport {
        static var titleLibrary: String { L10n.tr("li.title_library") }
        static var titleHidden: String { L10n.tr("li.title_hidden") }
        static var accessTitle: String { L10n.tr("li.access_title") }
        static var accessMessage: String { L10n.tr("li.access_message") }
        static var allowAccess: String { L10n.tr("li.allow_access") }
        static var openSettings: String { L10n.tr("li.open_settings") }
        static var limitedNote: String { L10n.tr("li.limited_note") }
        static var alreadyImported: String { L10n.tr("li.already_imported") }
        static func hiddenCount(_ a0: Int) -> String { L10n.tr("li.hidden_count", a0) }
        static var hiddenEmpty: String { L10n.tr("li.hidden_empty") }
        static var includeVideos: String { L10n.tr("li.include_videos") }
        static var includeHidden: String { L10n.tr("li.include_hidden") }
        static var skipImported: String { L10n.tr("li.skip_imported") }
        static var hideInVault: String { L10n.tr("li.hide_in_vault") }
        static func start(_ a0: Int) -> String { L10n.tr("li.start", a0) }
        static var startNote: String { L10n.tr("li.start_note") }
        static var autoSortOfferTitle: String { L10n.tr("li.autosort_offer_title") }
        static var autoSortOfferMessage: String { L10n.tr("li.autosort_offer_message") }
        static var autoSortEnable: String { L10n.tr("li.autosort_enable") }
        static var autoSortSkip: String { L10n.tr("li.autosort_skip") }
        static var importing: String { L10n.tr("li.importing") }
        static var keepOpen: String { L10n.tr("li.keep_open") }
        static var stop: String { L10n.tr("li.stop") }
        static var stoppedByUser: String { L10n.tr("li.stopped") }
        static var doneTitle: String { L10n.tr("li.done_title") }
        static var importedCount: String { L10n.tr("li.imported_count") }
        static var skippedCount: String { L10n.tr("li.skipped_count") }
        static var failedCount: String { L10n.tr("li.failed_count") }
        static var originalsDeletedCount: String { L10n.tr("li.originals_deleted_count") }
    }
}
