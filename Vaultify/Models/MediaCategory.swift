import Foundation
import SwiftData

extension VaultSchemaV1 {
    /// User category. Built-in ones (Favorites, Photos, Videos, Recent, Hidden, Large) are smart filters, not records.
    @Model
    final class MediaCategory {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        var symbol: String = "tag"
        var colorHex: String = "B46AFF"
        var sortOrder: Int = 0
        var createdAt: Date = Date()

        @Relationship(deleteRule: .nullify, inverse: \MediaItem.categories)
        var items: [MediaItem] = []

        init(name: String, symbol: String = "tag", colorHex: String = "B46AFF") {
            self.id = UUID()
            self.name = name
            self.symbol = symbol
            self.colorHex = colorHex
            self.createdAt = Date()
        }
    }
}
