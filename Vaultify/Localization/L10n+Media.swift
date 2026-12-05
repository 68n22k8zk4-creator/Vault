import Foundation

// Strings added in stage 4 (browser, downloads, player, playlists).
extension L10n {
    enum Browser {
        static var back: String { tr("br.back") }
        static var forward: String { tr("br.forward") }
        static var reload: String { tr("br.reload") }
        static var stop: String { tr("br.stop") }
        static var home: String { tr("br.home") }
        static var tabs: String { tr("br.tabs") }
        static var newTab: String { tr("br.new_tab") }
        static var newPrivateTab: String { tr("br.new_private") }
        static var closeTab: String { tr("br.close_tab") }
        static var startPage: String { tr("br.start_page") }
        static var addressPlaceholder: String { tr("br.address") }
        static var recent: String { tr("br.recent") }
        static var bookmarks: String { tr("br.bookmarks") }
        static var addBookmark: String { tr("br.add_bookmark") }
        static var bookmarkTitle: String { tr("br.bookmark_title") }
        static var bookmarkAdded: String { tr("br.bookmark_added") }
        static var alreadyBookmarked: String { tr("br.already_bookmarked") }
        static var quickAccess: String { tr("br.quick_access") }
        static var noBookmarks: String { tr("br.no_bookmarks") }
        static var history: String { tr("br.history") }
        static var noHistory: String { tr("br.no_history") }
        static var clearHistory: String { tr("br.clear_history") }
        static var clearHistoryConfirm: String { tr("br.clear_history.confirm") }
        static var clearCookies: String { tr("br.clear_cookies") }
        static var clearCache: String { tr("br.clear_cache") }
        static var clearConfirm: String { tr("br.clear_confirm") }
        static var clear: String { tr("br.clear") }
        static var cleared: String { tr("br.cleared") }
        static var searchEngine: String { tr("br.search_engine") }
        static var homepage: String { tr("br.homepage") }
        static var homepagePlaceholder: String { tr("br.homepage_placeholder") }
        static var saveHistory: String { tr("br.save_history") }
        static var privateFooter: String { tr("br.private_footer") }
        static var saveMedia: String { tr("br.save_media") }
        static var foundMedia: String { tr("br.found_media") }
        static var noMediaFound: String { tr("br.no_media") }
        static var cannotSave: String { tr("br.cannot_save") }
        static var cannotSaveReason: String { tr("br.cannot_save_reason") }
        static var streamNotSupported: String { tr("br.stream_unsupported") }
        static var protectedNotSupported: String { tr("br.protected_unsupported") }
        static func saveCount(_ a0: Int) -> String { tr("br.save_count", a0) }
    }

    enum Downloads {
        static var title: String { tr("dl.title") }
        static func active(_ a0: Int) -> String { tr("dl.active", a0) }
        static func completed(_ a0: Int) -> String { tr("dl.completed", a0) }
        static var noneActive: String { tr("dl.none_active") }
        static var noneCompleted: String { tr("dl.none_completed") }
        static func added(_ a0: String) -> String { tr("dl.added", a0) }
        static func saved(_ a0: String) -> String { tr("dl.saved", a0) }
        static func failed(_ a0: String) -> String { tr("dl.failed", a0) }
        static var queued: String { tr("dl.queued") }
        static var running: String { tr("dl.running") }
        static var paused: String { tr("dl.paused") }
        static var failedShort: String { tr("dl.failed_short") }
        static var cancelled: String { tr("dl.cancelled") }
        static var waitingForUnlock: String { tr("dl.waiting_unlock") }
        static func inVault(_ a0: String) -> String { tr("dl.in_vault", a0) }
        static var pause: String { tr("dl.pause") }
        static var resume: String { tr("dl.resume") }
        static var clearFinished: String { tr("dl.clear_finished") }
        static var defaultFolder: String { tr("dl.default_folder") }
        static var saveTo: String { tr("dl.save_to") }
        static var footer: String { tr("dl.footer") }
    }

    enum Player {
        static var title: String { tr("pl.title") }
        static var play: String { tr("pl.play") }
        static var pause: String { tr("pl.pause") }
        static var next: String { tr("pl.next") }
        static var previous: String { tr("pl.previous") }
        static func back(_ a0: Int) -> String { tr("pl.back", a0) }
        static func forward(_ a0: Int) -> String { tr("pl.forward", a0) }
        static var speed: String { tr("pl.speed") }
        static var defaultSpeed: String { tr("pl.default_speed") }
        static var seekStep: String { tr("pl.seek_step") }
        static var rememberPosition: String { tr("pl.remember") }
        static var autoplayNext: String { tr("pl.autoplay") }
        static var loop: String { tr("pl.loop") }
        static var settings: String { tr("pl.settings") }
        static var audioTrack: String { tr("pl.audio") }
        static var subtitles: String { tr("pl.subtitles") }
        static var subtitlesOff: String { tr("pl.subtitles_off") }
        static var upNext: String { tr("pl.up_next") }
        static var minimize: String { tr("pl.minimize") }
        static var expand: String { tr("pl.expand") }
        static var pip: String { tr("pl.pip") }
        static var inPiP: String { tr("pl.in_pip") }
        static var lock: String { tr("pl.lock") }
        static var unlock: String { tr("pl.unlock") }
        static var captureFrame: String { tr("pl.capture") }
        static var frameSaved: String { tr("pl.frame_saved") }
        static func resumeAt(_ a0: String) -> String { tr("pl.resume_at", a0) }
        static var gesturesFooter: String { tr("pl.gestures") }
    }

    enum Playlists {
        static var title: String { tr("pls.title") }
        static var create: String { tr("pls.create") }
        static var namePlaceholder: String { tr("pls.name") }
        static var emptyHint: String { tr("pls.empty") }
        static var addTo: String { tr("pls.add_to") }
        static func added(_ a0: Int, _ a1: String) -> String { tr("pls.added", a0, a1) }
        static var shuffle: String { tr("pls.shuffle") }
    }
}
