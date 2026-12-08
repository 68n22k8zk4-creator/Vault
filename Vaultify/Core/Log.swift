import OSLog

/// Local-only logging (os.Logger). Never logs file names or contents; nothing leaves the device.
enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.vaultify.app"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let security = Logger(subsystem: subsystem, category: "security")
    static let database = Logger(subsystem: subsystem, category: "database")
}
