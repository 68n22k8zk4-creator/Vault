import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class HistoryEntry {
        @Attribute(.unique) var id: UUID = UUID()
        var urlString: String = ""
        var title: String = ""
        var visitedAt: Date = Date()

        init(urlString: String, title: String) {
            self.id = UUID()
            self.urlString = urlString
            self.title = title
            self.visitedAt = Date()
        }
    }
}
