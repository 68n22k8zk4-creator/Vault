import Foundation
import SwiftData

/// Opens the SwiftData store at `Database/Vaultify.store` (local only, no CloudKit).
final class DatabaseManager {
    let container: ModelContainer

    init(storage: StorageManager) throws {
        let storeURL = storage.url(for: .database).appendingPathComponent("Vaultify.store")
        let schema = Schema(versionedSchema: VaultSchemaV1.self)
        let configuration = ModelConfiguration(
            "Vaultify",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            container = try ModelContainer(
                for: schema,
                migrationPlan: VaultMigrationPlan.self,
                configurations: [configuration]
            )
            Log.database.info("Store opened")
        } catch {
            Log.database.error("Store failed to open: \(error.localizedDescription, privacy: .public)")
            throw VaultError.databaseUnavailable(error.localizedDescription)
        }
    }

    @MainActor
    var mainContext: ModelContext { container.mainContext }

    /// Counts used by Settings and the backup reminder.
    @MainActor
    func itemCount() -> Int {
        let descriptor = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.trashedAt == nil })
        return (try? mainContext.fetchCount(descriptor)) ?? 0
    }
}
