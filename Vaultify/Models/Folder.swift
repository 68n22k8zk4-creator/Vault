import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class Folder {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        var colorHex: String = "8B35FF"
        var coverItemID: UUID?
        var sortOrder: Int = 0
        /// Not shown in gallery, search or counters.
        var isHidden: Bool = false
        /// Needs its own unlock (Face ID or folder PIN) to open.
        var isLocked: Bool = false
        var createdAt: Date = Date()
        var parent: Folder?

        @Relationship(deleteRule: .cascade, inverse: \Folder.parent)
        var children: [Folder] = []

        @Relationship(deleteRule: .nullify, inverse: \MediaItem.folder)
        var items: [MediaItem] = []

        init(name: String, colorHex: String = "8B35FF", parent: Folder? = nil) {
            self.id = UUID()
            self.name = name
            self.colorHex = colorHex
            self.parent = parent
            self.createdAt = Date()
        }
    }
}
