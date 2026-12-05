import Foundation
import Vision
import CoreML
import AVFoundation
import ImageIO
import Photos

/// Where auto-sort puts a file. Everything is decided on this iPhone; nothing is uploaded.
enum SortCategory: String, CaseIterable, Codable {
    case adult, screenshots, selfies, people, animals, food, nature, documents, vehicles, other

    var title: String {
        switch self {
        case .adult: return L10n.AutoSort.adult
        case .screenshots: return L10n.AutoSort.screenshots
        case .selfies: return L10n.AutoSort.selfies
        case .people: return L10n.AutoSort.people
        case .animals: return L10n.AutoSort.animals
        case .food: return L10n.AutoSort.food
        case .nature: return L10n.AutoSort.nature
        case .documents: return L10n.AutoSort.documents
        case .vehicles: return L10n.AutoSort.vehicles
        case .other: return L10n.AutoSort.other
        }
    }

    var colorHex: String {
        switch self {
        case .adult: return "#E5484D"
        case .screenshots: return "#8E8E93"
        case .selfies: return "#F5A524"
        case .people: return "#A78BFA"
        case .animals: return "#C2884B"
        case .food: return "#F97316"
        case .nature: return "#30A46C"
        case .documents: return "#3E63DD"
        case .vehicles: return "#0EA5E9"
        case .other: return "#6E6E80"
        }
    }
}

/// 18+ sensitivity: lower threshold = more files counted as adult.
enum AdultSensitivity: String, CaseIterable, Identifiable {
    case strict, normal, relaxed
    var id: String { rawValue }

    var threshold: Float {
        switch self {
        case .strict: return 0.6
        case .normal: return 0.8
        case .relaxed: return 0.92
        }
    }

    var title: String {
        switch self {
        case .strict: return L10n.AutoSort.sensitivityStrict
        case .normal: return L10n.AutoSort.sensitivityNormal
        case .relaxed: return L10n.AutoSort.sensitivityRelaxed
        }
    }
}

/// Facts about the source asset that help sorting (from Photos, not from the pixels).
struct AssetHints: Sendable {
    var isScreenshot = false
    var isSelfie = false
}

/// On-device classifier: an open-source NSFW model (NSFWDetector, BSD-3, bundled at build time if available)
/// for 18+, Vision's built-in scene labels and face detection for the rest.
final class AutoSorter: @unchecked Sendable {
    static let modelName = "NSFWClassifier"

    private let nsfwModel: VNCoreMLModel?
    private let threshold: Float

    /// False when this build doesn't contain the 18+ model (then nothing is sorted into 18+).
    var canDetectAdult: Bool { nsfwModel != nil }

    static var isAdultModelBundled: Bool {
        Bundle.main.url(forResource: modelName, withExtension: "mlmodelc") != nil
    }

    init(sensitivity: AdultSensitivity) {
        threshold = sensitivity.threshold
        if let url = Bundle.main.url(forResource: Self.modelName, withExtension: "mlmodelc"),
           let model = try? MLModel(contentsOf: url) {
            nsfwModel = try? VNCoreMLModel(for: model)
        } else {
            nsfwModel = nil
        }
    }

    // MARK: - Labels

    private static let groups: [(SortCategory, [String])] = [
        (.documents, ["document", "receipt", "paper", "handwriting", "text", "menu", "book", "whiteboard", "chart"]),
        (.animals, ["animal", "cat", "dog", "bird", "horse", "fish", "pet", "mammal", "insect", "reptile", "puppy", "kitten"]),
        (.food, ["food", "meal", "dish", "dessert", "fruit", "vegetable", "drink", "beverage", "baked", "pizza", "sushi", "cake", "coffee"]),
        (.vehicles, ["vehicle", "car", "automobile", "motorcycle", "bicycle", "airplane", "aircraft", "train", "boat", "truck", "bus"]),
        (.nature, ["sky", "mountain", "beach", "sea", "ocean", "lake", "forest", "plant", "flower", "tree", "landscape",
                   "sunset", "sunrise", "snow", "waterfall", "river", "field", "cloud", "desert"])
    ]

    // MARK: - Classify

    /// Plain-text file in the temporary folder → category. Never throws: unknown means `.other`.
    func classify(fileURL: URL, isVideo: Bool, hints: AssetHints) -> SortCategory {
        let images = isVideo ? Self.videoFrames(fileURL, count: 6) : [Self.image(fileURL)].compactMap { $0 }
        guard !images.isEmpty else { return hints.isScreenshot ? .screenshots : .other }

        if let nsfwModel, images.contains(where: { adultScore($0, model: nsfwModel) >= threshold }) {
            return .adult
        }
        if hints.isScreenshot { return .screenshots }
        if hints.isSelfie { return .selfies }

        let main = images[images.count / 2]
        if hasPeople(main) { return .people }
        let labels = sceneLabels(main)
        for (category, words) in Self.groups {
            if labels.contains(where: { label in words.contains { label.contains($0) } }) {
                return category
            }
        }
        return .other
    }

    private func adultScore(_ image: CGImage, model: VNCoreMLModel) -> Float {
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .centerCrop
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let results = request.results as? [VNClassificationObservation] else { return 0 }
        if let nsfw = results.first(where: { $0.identifier.lowercased() == "nsfw" }) { return nsfw.confidence }
        if let sfw = results.first(where: { $0.identifier.lowercased() == "sfw" }) { return 1 - sfw.confidence }
        return 0
    }

    private func hasPeople(_ image: CGImage) -> Bool {
        let request = VNDetectFaceRectanglesRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let faces = request.results else { return false }
        // Small faces in the background (a crowd far away) don't make it a people photo.
        return faces.contains { $0.boundingBox.width * $0.boundingBox.height > 0.01 }
    }

    /// Vision's built-in scene labels with reasonable confidence.
    private func sceneLabels(_ image: CGImage) -> [String] {
        let request = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let results = request.results else { return [] }
        return results.filter { $0.confidence > 0.35 }.prefix(12).map { $0.identifier.lowercased() }
    }

    // MARK: - Pixels

    static func image(_ url: URL, maxSize: Int = 640) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func videoFrames(_ url: URL, count: Int) -> [CGImage] {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(asset.duration)
        guard duration.isFinite, duration > 0 else { return [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        return (0..<count).compactMap { index in
            let seconds = duration * (Double(index) + 0.5) / Double(count)
            return try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil)
        }
    }
}
