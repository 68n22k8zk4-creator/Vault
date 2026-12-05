import SwiftUI
import Observation

enum AppTab: Hashable, CaseIterable {
    case gallery, folders, browser, settings
}

/// Flows started from the "+" menu.
enum AddFlow: String, Identifiable {
    case importPhotos, importVideos, importFiles, newFolder, newCategory, restoreBackup, importLibrary, importHidden
    var id: String { rawValue }
}

/// Global navigation state. Each tab keeps its own NavigationStack, so switching tabs never loses position.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .gallery
    var isAddMenuPresented = false
    /// Chosen in the "+" menu; started after the menu sheet has closed.
    var queuedFlow: AddFlow?
    var activeFlow: AddFlow?
    /// Selection mode replaces the tab bar with the action bar.
    var hidesTabBar = false
    /// "+" → Create archive: the gallery enters selection mode.
    var archiveSelectionRequested = false

    func select(_ tab: AppTab) {
        guard tab != selectedTab else { return }
        selectedTab = tab
        Haptics.selection()
    }

    func queue(_ flow: AddFlow) {
        queuedFlow = flow
        isAddMenuPresented = false
    }

    func startQueuedFlow() {
        activeFlow = queuedFlow
        queuedFlow = nil
    }

    func requestArchiveSelection() {
        isAddMenuPresented = false
        selectedTab = .gallery
        archiveSelectionRequested = true
    }
}
