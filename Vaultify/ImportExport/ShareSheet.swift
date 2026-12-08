import SwiftUI

/// System share sheet (Telegram, AirDrop, Mail, other apps…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    let onComplete: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onComplete() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// What the export sheets show. Plaintext URLs are deleted when the sheet closes.
struct ExportPayload: Identifiable {
    enum Mode { case share, files }
    let id = UUID()
    let urls: [URL]
    let mode: Mode
}
