import SwiftUI
import Observation

/// Long-lived services created once at launch.
@MainActor
final class Services {
    let storage: StorageManager
    let database: DatabaseManager
    let security: SecurityManager
    let thumbnails: ThumbnailService
    let toasts: ToastCenter
    let repository: MediaRepository
    let importer: ImportService
    let exporter: ExportService
    let downloads: DownloadManager
    let browser: BrowserManager
    let player: PlayerController
    let folderLocks: FolderLockStore
    let backups: BackupManager
    let maintenance: VaultMaintenance
    let duplicates: DuplicateScanner
    let libraryImporter: PhotoLibraryImporter

    init(storage: StorageManager, database: DatabaseManager, security: SecurityManager) {
        self.storage = storage
        self.database = database
        self.security = security
        thumbnails = ThumbnailService(storage: storage)
        toasts = ToastCenter()
        repository = MediaRepository(
            storage: storage, security: security, thumbnails: thumbnails, context: database.mainContext
        )
        importer = ImportService(repository: repository, storage: storage, thumbnails: thumbnails, toasts: toasts)
        exporter = ExportService(repository: repository, storage: storage)
        downloads = DownloadManager(repository: repository, importer: importer, storage: storage, toasts: toasts)
        browser = BrowserManager(repository: repository, downloads: downloads, toasts: toasts)
        player = PlayerController(repository: repository, importer: importer, toasts: toasts)
        folderLocks = FolderLockStore(storage: storage)
        backups = BackupManager(
            storage: storage, repository: repository, thumbnails: thumbnails,
            folderLocks: folderLocks, security: security, toasts: toasts
        )
        maintenance = VaultMaintenance(storage: storage, repository: repository, thumbnails: thumbnails, security: security)
        duplicates = DuplicateScanner(repository: repository, storage: storage, security: security)
        libraryImporter = PhotoLibraryImporter(storage: storage, repository: repository, importer: importer, toasts: toasts)
        // A restore interrupted mid-swap is undone before anything reads the vault.
        BackupRestorer.recoverInterruptedSwap(storage: storage, context: database.mainContext)
        storage.clearBackupLeftovers()
        importer.onBackupOpened = { [weak backups = self.backups] url in
            backups?.pendingRestoreURLs.append(url)
        }
    }
}

/// Builds the app at launch. If storage or the database cannot open, the app shows a clear
/// error screen instead of crashing — and never touches existing data.
@MainActor
@Observable
final class AppEnvironment {
    let theme = ThemeManager()
    let localization = LocalizationManager.shared
    let router = AppRouter()
    let services: Services?
    let startupError: String?

    init() {
        do {
            let storage = try StorageManager()
            try storage.prepare()
            let database = try DatabaseManager(storage: storage)
            let security = SecurityManager(keys: KeyManager(storage: storage))
            services = Services(storage: storage, database: database, security: security)
            startupError = nil
        } catch {
            Log.app.error("Startup failed: \(error.localizedDescription, privacy: .public)")
            services = nil
            startupError = error.localizedDescription
        }
        let themeManager = self.theme
        services?.backups.onSettingsRestored = { settings in themeManager.apply(settings: settings) }
    }
}

private struct ServicesKey: EnvironmentKey {
    static let defaultValue: Services? = nil
}

extension EnvironmentValues {
    var services: Services? {
        get { self[ServicesKey.self] }
        set { self[ServicesKey.self] = newValue }
    }
}
