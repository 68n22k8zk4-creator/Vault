import SwiftUI

@main
struct VaultifyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
        }
    }
}
