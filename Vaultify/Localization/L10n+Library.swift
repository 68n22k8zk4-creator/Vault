import Foundation

// Strings added in stage 3 (gallery, folders, categories, trash, import/export, viewer).
extension L10n {
    enum Actions {
        static var share: String { tr("act.share") }
        static var move: String { tr("act.move") }
        static var moveTo: String { tr("act.move_to") }
        static var favorite: String { tr("act.favorite") }
        static var unfavorite: String { tr("act.unfavorite") }
        static var delete: String { tr("act.delete") }
        static var moveToTrash: String { tr("act.move_to_trash") }
        static func trashConfirm(_ a0: Int) -> String { tr("act.trash_confirm", a0) }
        static func trashed(_ a0: Int) -> String { tr("act.trashed", a0) }
        static func moved(_ a0: Int) -> String { tr("act.moved", a0) }
        static var hide: String { tr("act.hide") }
        static var unhide: String { tr("act.unhide") }
        static func hidden(_ a0: Int) -> String { tr("act.hidden", a0) }
        static func unhidden(_ a0: Int) -> String { tr("act.unhidden", a0) }
        static var category: String { tr("act.category") }
        static var saveToPhotos: String { tr("act.save_photos") }
        static var saveToFiles: String { tr("act.save_files") }
        static var zip: String { tr("act.zip") }
        static var more: String { tr("act.more") }
        static func savedToPhotos(_ a0: Int) -> String { tr("act.saved_photos", a0) }
        static var savedToFiles: String { tr("act.saved_files") }
        static var selectForArchive: String { tr("act.select_for_archive") }
    }

    enum Library {
        static var select: String { tr("lib.select") }
        static var selectAll: String { tr("lib.select_all") }
        static var deselectAll: String { tr("lib.deselect_all") }
        static func selected(_ a0: Int) -> String { tr("lib.selected", a0) }
        static var searchPrompt: String { tr("lib.search") }
        static var options: String { tr("lib.options") }
        static var layout: String { tr("lib.layout") }
        static var layoutGrid: String { tr("lib.layout_grid") }
        static var layoutList: String { tr("lib.layout_list") }
        static var columns: String { tr("lib.columns") }
        static var sortBy: String { tr("lib.sort_by") }
        static var order: String { tr("lib.order") }
        static var ascending: String { tr("lib.ascending") }
        static var descending: String { tr("lib.descending") }
        static var sortDateAdded: String { tr("lib.sort.added") }
        static var sortDateCreated: String { tr("lib.sort.created") }
        static var sortSize: String { tr("lib.sort.size") }
        static var sortName: String { tr("lib.sort.name") }
        static var sortDuration: String { tr("lib.sort.duration") }
        static var sortType: String { tr("lib.sort.type") }
        static var filterAll: String { tr("lib.f.all") }
        static var filterPhotos: String { tr("lib.f.photos") }
        static var filterVideos: String { tr("lib.f.videos") }
        static var filterGIF: String { tr("lib.f.gif") }
        static var filterFavorites: String { tr("lib.f.favorites") }
        static var filterRecent: String { tr("lib.f.recent") }
        static var filterHidden: String { tr("lib.f.hidden") }
        static var filterLarge: String { tr("lib.f.large") }
        static var emptyMessage: String { tr("lib.empty.message") }
        static var importAction: String { tr("lib.import") }
        static var nothingFound: String { tr("lib.nothing") }
        static var nothingFoundMessage: String { tr("lib.nothing.message") }
    }

    enum Folders {
        static var myFolders: String { tr("fold.mine") }
        static var searchPrompt: String { tr("fold.search") }
        static var emptyHint: String { tr("fold.empty_hint") }
        static var namePlaceholder: String { tr("fold.name") }
        static var color: String { tr("fold.color") }
        static var created: String { tr("fold.created") }
        static var edit: String { tr("fold.edit") }
        static var newSubfolder: String { tr("fold.new_sub") }
        static var moveFolder: String { tr("fold.move") }
        static var delete: String { tr("fold.delete") }
        static var deleteTitle: String { tr("fold.delete.title") }
        static var deleteMessage: String { tr("fold.delete.message") }
        static var deleteKeepFiles: String { tr("fold.delete.keep") }
        static var deleteWithFiles: String { tr("fold.delete.files") }
        static var noFolder: String { tr("fold.none") }
        static var cannotMoveIntoItself: String { tr("fold.move.self") }
        static var setCover: String { tr("fold.cover") }
        static var sortDate: String { tr("fold.sort.date") }
        static var sortCount: String { tr("fold.sort.count") }
    }

    enum Categories {
        static var title: String { tr("cat.title") }
        static var emptyHint: String { tr("cat.empty_hint") }
        static var namePlaceholder: String { tr("cat.name") }
        static var icon: String { tr("cat.icon") }
        static var created: String { tr("cat.created") }
        static var edit: String { tr("cat.edit") }
        static var delete: String { tr("cat.delete") }
        static var deleteTitle: String { tr("cat.delete.title") }
        static var deleteMessage: String { tr("cat.delete.message") }
        static var noneYet: String { tr("cat.none") }
        static var removeFrom: String { tr("cat.remove_from") }
    }

    enum Trash {
        static var title: String { tr("trash.title") }
        static var restore: String { tr("trash.restore") }
        static func restored(_ a0: Int) -> String { tr("trash.restored", a0) }
        static var deleteForever: String { tr("trash.delete_forever") }
        static func deleteForeverConfirm(_ a0: Int) -> String { tr("trash.delete_forever.confirm", a0) }
        static var empty: String { tr("trash.empty") }
        static var emptyConfirm: String { tr("trash.empty.confirm") }
        static var emptyTitle: String { tr("trash.empty.title") }
        static var emptyMessage: String { tr("trash.empty.message") }
        static func autoDelete(_ a0: Int) -> String { tr("trash.auto_delete", a0) }
        static var keptForever: String { tr("trash.kept") }
        static var autoClean: String { tr("trash.auto_clean") }
        static func retentionDays(_ a0: Int) -> String { tr("trash.retention_days", a0) }
        static var retentionNever: String { tr("trash.retention_never") }
    }

    enum Import {
        static func progress(_ a0: Int, _ a1: Int) -> String { tr("imp.progress", a0, a1) }
        static func done(_ a0: Int) -> String { tr("imp.done", a0) }
        static func doneWithErrors(_ a0: Int, _ a1: Int) -> String { tr("imp.done_errors", a0, a1) }
        static var backupLater: String { tr("imp.backup_later") }
    }

    enum Export {
        static var photosDenied: String { tr("exp.photos_denied") }
    }

    enum Viewer {
        static var info: String { tr("view.info") }
        static var openDocument: String { tr("view.open_doc") }
    }

    enum Info {
        static var name: String { tr("info.name") }
        static var format: String { tr("info.format") }
        static var resolution: String { tr("info.resolution") }
        static var size: String { tr("info.size") }
        static var duration: String { tr("info.duration") }
        static var frameRate: String { tr("info.fps") }
        static var codec: String { tr("info.codec") }
        static var created: String { tr("info.created") }
        static var imported: String { tr("info.imported") }
        static var folder: String { tr("info.folder") }
        static var checksum: String { tr("info.checksum") }
        static var rename: String { tr("info.rename") }
        static var encryptedNote: String { tr("info.encrypted_note") }
    }
}
