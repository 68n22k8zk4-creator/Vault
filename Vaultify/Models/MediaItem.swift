import Foundation
import SwiftData

extension VaultSchemaV1 {
    /// One stored file. The bytes live encrypted on disk at `relativePath`; this is metadata only.
    @Model
    final class MediaItem {
        @Attribute(.unique) var id: UUID = UUID()
        var name: String = ""
        var kindRaw: String = MediaKind.photo.rawValue
        var uti: String = ""
        var byteSize: Int64 = 0
        var sha256: String = ""
        var featurePrint: Data?
        var width: Int = 0
        var height: Int = 0
        var duration: Double = 0
        var frameRate: Double = 0
        var codec: String?
        var createdAt: Date = Date()
        var importedAt: Date = Date()
        var relativePath: String = ""
        var thumbnailPath: String?
        var isFavorite: Bool = false
        var isHidden: Bool = false
        var trashedAt: Date?
        var playbackPosition: Double = 0
        var lastViewedAt: Date?
        var folder: Folder?
        var categories: [MediaCategory] = []

        init(id: UUID = UUID(), name: String, kind: MediaKind, relativePath: String) {
            self.id = id
            self.name = name
            self.kindRaw = kind.rawValue
            self.relativePath = relativePath
            self.importedAt = Date()
            self.createdAt = Date()
        }

        var kind: MediaKind {
            get { MediaKind(rawValue: kindRaw) ?? .document }
            set { kindRaw = newValue.rawValue }
        }

        var isInTrash: Bool { trashedAt != nil }
    }
}
