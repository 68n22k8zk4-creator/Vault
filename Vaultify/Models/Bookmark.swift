import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class Bookmark {
        @Attribute(.unique) var id: UUID = UUID()
        var title: String = ""
        var urlString: String = ""
        var faviconPath: String?
        var folderName: String?
        var isQuickAccess: Bool = false
        var sortOrder: Int = 0
        var createdAt: Date = Date()

        init(title: String, urlString: String, isQuickAccess: Bool = false, sortOrder: Int = 0) {
            self.id = UUID()
            self.title = title
            self.urlString = urlString
            self.isQuickAccess = isQuickAccess
            self.sortOrder = sortOrder
            self.createdAt = Date()
        }
    }
}
