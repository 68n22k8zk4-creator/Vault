import Foundation

// Strings added in stage 5 (protection, private viewing).
extension L10n {
    enum Protection {
        static var title: String { tr("prot.title") }
        static var unlock: String { tr("prot.unlock") }
        static var hiddenTitle: String { tr("prot.hidden_title") }
        static var confirmTitle: String { tr("prot.confirm_title") }
        static var enterFolderPIN: String { tr("prot.enter_folder_pin") }
        static var hideFolder: String { tr("prot.hide_folder") }
        static var showFolder: String { tr("prot.show_folder") }
        static var protectFolder: String { tr("prot.protect") }
        static var unprotectFolder: String { tr("prot.unprotect") }
        static var setFolderPIN: String { tr("prot.set_pin") }
        static var removeFolderPIN: String { tr("prot.remove_pin") }
        static var newFolderPIN: String { tr("prot.new_pin") }
        static var repeatFolderPIN: String { tr("prot.repeat_pin") }
        static var folderPINSet: String { tr("prot.pin_set") }
        static var revealHidden: String { tr("prot.reveal") }
        static var concealHidden: String { tr("prot.conceal") }
        static var privateViewing: String { tr("prot.private") }
        static var privateViewingHint: String { tr("prot.private_hint") }
        static var hideOnCapture: String { tr("prot.hide_capture") }
        static var captureHidden: String { tr("prot.capture_hidden") }
        static var appSwitcherCover: String { tr("prot.switcher") }
        static var noNotificationContent: String { tr("prot.notifications") }
        static var footer: String { tr("prot.footer") }
    }
}
