import UIKit

/// Receives background URLSession events (downloads finishing while Vaultify is suspended).
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var backgroundSessionCompletion: (() -> Void)?

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Self.backgroundSessionCompletion = completionHandler
    }
}
