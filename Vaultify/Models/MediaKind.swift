import Foundation
import UniformTypeIdentifiers

enum MediaKind: String, CaseIterable, Codable {
    case photo, video, gif, document

    /// Where the encrypted file is stored.
    var directory: VaultDirectory {
        switch self {
        case .photo, .gif: return .photos
        case .video: return .videos
        case .document: return .documents
        }
    }

    static func from(type: UTType) -> MediaKind {
        if type.conforms(to: .gif) { return .gif }
        if type.conforms(to: .image) { return .photo }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        return .document
    }
}

enum DownloadState: String, Codable {
    case queued, running, paused, completed, failed, cancelled
}
