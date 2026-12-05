import SwiftUI

/// Gallery tab root.
struct GalleryView: View {
    var body: some View {
        NavigationStack {
            MediaCollectionView(scope: .library, title: L10n.Tabs.gallery, isTabRoot: true)
        }
    }
}
