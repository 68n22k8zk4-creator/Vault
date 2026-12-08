import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class BackupRecord {
        @Attribute(.unique) var id: UUID = UUID()
        var createdAt: Date = Date()
        var fileCount: Int = 0
        var byteSize: Int64 = 0
        var partCount: Int = 1
        var destinationName: String = ""
        var verified: Bool = false

        init(id: UUID, fileCount: Int, byteSize: Int64, partCount: Int, destinationName: String, verified: Bool) {
            self.id = id
            self.createdAt = Date()
            self.fileCount = fileCount
            self.byteSize = byteSize
            self.partCount = partCount
            self.destinationName = destinationName
            self.verified = verified
        }
    }
}
