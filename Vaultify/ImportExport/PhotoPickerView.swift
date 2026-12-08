import SwiftUI
import PhotosUI

/// System photo picker. Returns only what the user picks.
struct PhotoPickerView: UIViewControllerRepresentable {
    enum Filter { case images, videos, all }

    let filter: Filter
    let onFinish: ([PHPickerResult]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        // The shared library makes results carry asset identifiers (needed to remove originals later).
        // Picking itself still needs no permission.
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = 0
        configuration.preferredAssetRepresentationMode = .current
        configuration.selection = .ordered
        switch filter {
        case .images: configuration.filter = .any(of: [.images, .livePhotos])
        case .videos: configuration.filter = .videos
        case .all: configuration.filter = .any(of: [.images, .videos, .livePhotos])
        }
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onFinish: ([PHPickerResult]) -> Void
        init(onFinish: @escaping ([PHPickerResult]) -> Void) { self.onFinish = onFinish }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            onFinish(results)
        }
    }
}
