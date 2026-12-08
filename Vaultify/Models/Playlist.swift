import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class Playlist {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        /// Ordered item IDs; items may appear in several playlists.
        var itemIDs: [UUID] = []
        var createdAt: Date = Date()

        init(name: String, itemIDs: [UUID] = []) {
            self.id = UUID()
            self.name = name
            self.itemIDs = itemIDs
            self.createdAt = Date()
        }
    }
}
