import UIKit
import ImageIO
import AVFoundation

/// Metadata and a thumbnail extracted from a plaintext file before it is encrypted.
struct MediaProbe: Sendable {
    var width = 0
    var height = 0
    var duration: Double = 0
    var frameRate: Double = 0
    var codec: String?
    var createdAt: Date?
    var thumbnailJPEG: Data?
}

enum MediaProber {
    static let thumbnailPixelSize = 480

    static func probe(url: URL, kind: MediaKind) async -> MediaProbe {
        switch kind {
        case .photo, .gif: return probeImage(url)
        case .video: return await probeVideo(url)
        case .document: return MediaProbe()
        }
    }

    static func probeImage(_ url: URL) -> MediaProbe {
        var probe = MediaProbe()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return probe }
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
            let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
            let orientation = properties[kCGImagePropertyOrientation] as? UInt32 ?? 1
            let rotated = (5...8).contains(orientation)
            probe.width = rotated ? height : width
            probe.height = rotated ? width : height
            if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
               let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                probe.createdAt = exifDateFormatter.date(from: original)
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            probe.thumbnailJPEG = UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
        }
        return probe
    }

    static func probeVideo(_ url: URL) async -> MediaProbe {
        var probe = MediaProbe()
        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration), duration.seconds.isFinite {
            probe.duration = duration.seconds
        }
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first,
           let loaded = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions) {
            let (size, transform, fps, formats) = loaded
            let rect = CGRect(origin: .zero, size: size).applying(transform)
            probe.width = Int(abs(rect.width))
            probe.height = Int(abs(rect.height))
            probe.frameRate = Double(fps)
            if let format = formats.first {
                probe.codec = fourCC(CMFormatDescriptionGetMediaSubType(format))
            }
        }
        if let item = try? await asset.load(.creationDate), let date = try? await item.load(.dateValue) {
            probe.createdAt = date
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: thumbnailPixelSize, height: thumbnailPixelSize)
        let time = CMTime(seconds: min(1, probe.duration / 2), preferredTimescale: 600)
        if let result = try? await generator.image(at: time) {
            probe.thumbnailJPEG = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.8)
        }
        return probe
    }

    private static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
        let text = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
        switch text {
        case "avc1", "avc3": return "H.264"
        case "hvc1", "hev1": return "HEVC"
        case "ap4h", "apch", "apcn", "apcs", "apco": return "ProRes"
        case "av01": return "AV1"
        case "vp09": return "VP9"
        default: return text.uppercased()
        }
    }

    private static let exifDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter
    }()
}
