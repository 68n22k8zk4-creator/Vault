import Foundation
import SwiftData

extension VaultSchemaV1 {
    @Model
    final class DownloadRecord {
        @Attribute(.unique) var id: UUID = UUID()
        var sourceURL: String = ""
        var fileName: String = ""
        var stateRaw: String = DownloadState.queued.rawValue
        var receivedBytes: Int64 = 0
        var expectedBytes: Int64 = 0
        var targetFolderID: UUID?
        var resumeDataPath: String?
        var mediaItemID: UUID?
        var createdAt: Date = Date()

        init(sourceURL: String, fileName: String, targetFolderID: UUID? = nil) {
            self.id = UUID()
            self.sourceURL = sourceURL
            self.fileName = fileName
            self.targetFolderID = targetFolderID
            self.createdAt = Date()
        }

        var state: DownloadState {
            get { DownloadState(rawValue: stateRaw) ?? .failed }
            set { stateRaw = newValue.rawValue }
        }
    }
}
