import Foundation
import SwiftData
import Vision
import CryptoKit
import Observation

struct DuplicateGroup: Identifiable {
    enum Kind { case exact, similar }

    let id = UUID()
    let kind: Kind
    var items: [MediaItem]
    var keepID: UUID

    var removable: [MediaItem] { items.filter { $0.id != keepID } }
    var removableBytes: Int64 { removable.reduce(0) { $0 + $1.byteSize } }
}

/// One original (the copy Vaultify suggests keeping) and one duplicate of it — shown in the gallery's
/// "Duplicates" chip; tapping it asks "Delete the duplicate?".
struct DuplicatePair: Identifiable {
    let groupID: UUID
    let kind: DuplicateGroup.Kind
    let original: MediaItem
    let duplicate: MediaItem

    var id: String { DuplicateScanner.pairKey(original.id, duplicate.id) }
}

/// Finds exact copies (same SHA-256) and visually similar photos/videos (Vision feature prints of
/// the thumbnails). Results are suggestions: nothing is removed without the user's confirmation,
/// and removal only moves files to the trash.
@MainActor
@Observable
final class DuplicateScanner {
    /// Smaller = stricter. Vision feature-print distance between near-identical shots is usually well below this.
    nonisolated static let similarityThreshold: Float = 0.40
    /// Similar shots are compared only with items created within this window of each other.
    nonisolated static let window: TimeInterval = 48 * 3600
    nonisolated static let maxNeighbors = 80

    private let repository: MediaRepository
    private let storage: StorageManager
    private let security: SecurityManager

    private(set) var isScanning = false
    private(set) var progress: Double = 0
    private(set) var groups: [DuplicateGroup] = []
    private(set) var hasScanned = false
    /// Pairs the user answered "No" for; never shown again.
    private(set) var dismissedPairs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "vaultify.duplicates.dismissed") ?? [])
    @ObservationIgnored private var lastSignature = ""

    init(repository: MediaRepository, storage: StorageManager, security: SecurityManager) {
        self.repository = repository
        self.storage = storage
        self.security = security
    }

    var exactGroups: [DuplicateGroup] { groups.filter { $0.kind == .exact } }
    var similarGroups: [DuplicateGroup] { groups.filter { $0.kind == .similar } }
    var totalRemovableBytes: Int64 { groups.reduce(0) { $0 + $1.removableBytes } }

    /// Only what the user can currently see: hidden items and protected folders stay out unless unlocked.
    private func visibleItems() -> [MediaItem] {
        let items = (try? repository.context.fetch(FetchDescriptor<MediaItem>(predicate: #Predicate { $0.trashedAt == nil }))) ?? []
        let folders = (try? repository.context.fetch(FetchDescriptor<Folder>())) ?? []
        let protected = MediaQuery.protectedFolderIDs(folders).subtracting(security.unlockedFolderIDs)
        return items.filter { item in
            if item.isHidden && !security.hiddenRevealed { return false }
            if let folderID = item.folder?.id, protected.contains(folderID) { return false }
            return true
        }
    }

    func scan() async {
        guard !isScanning, let key = security.masterKey else { return }
        isScanning = true
        progress = 0
        defer { isScanning = false }

        let items = visibleItems()
        var result: [DuplicateGroup] = []

        // 1. Exact copies.
        var bySHA: [String: [MediaItem]] = [:]
        for item in items where !item.sha256.isEmpty {
            bySHA[item.sha256, default: []].append(item)
        }
        var duplicateIDs = Set<UUID>()
        for (_, copies) in bySHA where copies.count > 1 {
            let keep = Self.suggestedKeep(copies)
            result.append(DuplicateGroup(kind: .exact, items: copies, keepID: keep.id))
            copies.filter { $0.id != keep.id }.forEach { duplicateIDs.insert($0.id) }
        }

        // 2. Similar photos and videos (one representative per exact group).
        let visual = items.filter { $0.kind != .document && !duplicateIDs.contains($0.id) && $0.thumbnailPath != nil }
            .sorted { $0.createdAt < $1.createdAt }
        let inputs = visual.map { item in
            SimilarityInput(
                id: item.id, createdAt: item.createdAt, isVideo: item.kind == .video,
                duration: item.duration, aspect: item.height > 0 ? Double(item.width) / Double(item.height) : 0,
                thumbnail: storage.absoluteURL(forRelativePath: item.thumbnailPath ?? ""),
                cachedPrint: item.featurePrint
            )
        }
        let keyData = VaultCrypto.keyData(key)
        let reporter = Self.makeReporter(owner: self)
        let output = await Task.detached(priority: .utility) {
            Self.findSimilar(inputs, keyData: keyData, report: reporter)
        }.value

        // Cache newly computed prints so the next scan is fast.
        let byID = Dictionary(uniqueKeysWithValues: visual.map { ($0.id, $0) })
        for (id, print) in output.newPrints {
            if let item = byID[id] { item.featurePrint = print }
        }
        repository.save()

        for cluster in output.clusters {
            let members = cluster.compactMap { byID[$0] }
            guard members.count > 1 else { continue }
            result.append(DuplicateGroup(kind: .similar, items: members, keepID: Self.suggestedKeep(members).id))
        }

        groups = result.sorted { $0.removableBytes > $1.removableBytes }
        progress = 1
        hasScanned = true
        lastSignature = librarySignature()
    }

    /// Built outside the main actor: called from the background scan.
    nonisolated private static func makeReporter(owner: DuplicateScanner) -> SimilarityProgress {
        SimilarityProgress { [weak owner] value in
            Task { @MainActor in owner?.progress = value }
        }
    }

    // MARK: - Pairs (gallery)

    nonisolated static func pairKey(_ a: UUID, _ b: UUID) -> String {
        [a.uuidString, b.uuidString].sorted().joined(separator: "|")
    }

    var pairs: [DuplicatePair] {
        var result: [DuplicatePair] = []
        for group in groups {
            guard let original = group.items.first(where: { $0.id == group.keepID }), original.trashedAt == nil else { continue }
            for item in group.items where item.id != group.keepID && item.trashedAt == nil {
                guard !dismissedPairs.contains(Self.pairKey(original.id, item.id)) else { continue }
                result.append(DuplicatePair(groupID: group.id, kind: group.kind, original: original, duplicate: item))
            }
        }
        return result
    }

    /// Scans when opened for the first time or after the library changed (new imports, deletions).
    func scanIfNeeded() async {
        let signature = librarySignature()
        guard !hasScanned || signature != lastSignature else { return }
        await scan()
    }

    private func librarySignature() -> String {
        var descriptor = FetchDescriptor<MediaItem>(
            predicate: #Predicate { $0.trashedAt == nil },
            sortBy: [SortDescriptor(\.importedAt, order: .reverse)]
        )
        let count = (try? repository.context.fetchCount(descriptor)) ?? 0
        descriptor.fetchLimit = 1
        let latest = (try? repository.context.fetch(descriptor).first?.importedAt.timeIntervalSince1970) ?? 0
        return "\(count)-\(latest)-\(security.hiddenRevealed)-\(security.unlockedFolderIDs.count)"
    }

    /// "Yes": the duplicate goes to the trash (restorable for the trash retention period).
    func deleteDuplicate(_ pair: DuplicatePair) {
        repository.trash([pair.duplicate])
        remove(pair.duplicate.id, from: pair.groupID)
    }

    /// Keep the duplicate instead: the original goes to the trash.
    func deleteOriginal(_ pair: DuplicatePair) {
        repository.trash([pair.original])
        guard let index = groups.firstIndex(where: { $0.id == pair.groupID }) else { return }
        groups[index].keepID = pair.duplicate.id
        remove(pair.original.id, from: pair.groupID)
    }

    /// "No": not a duplicate for the user; this pair is not shown again.
    func ignore(_ pair: DuplicatePair) {
        dismissedPairs.insert(pair.id)
        UserDefaults.standard.set(Array(dismissedPairs), forKey: "vaultify.duplicates.dismissed")
    }

    private func remove(_ itemID: UUID, from groupID: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[index].items.removeAll { $0.id == itemID }
        if groups[index].items.count < 2 { groups.remove(at: index) }
    }

    func setKeep(_ itemID: UUID, in groupID: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[index].keepID = itemID
    }

    /// Moves every item except the chosen one to the trash.
    func trashDuplicates(in groupID: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        repository.trash(groups[index].removable)
        groups.remove(at: index)
    }

    func trashAll() {
        repository.trash(groups.flatMap(\.removable))
        groups.removeAll()
    }

    /// Highest resolution, then largest file, then favorite, then the earliest import.
    static func suggestedKeep(_ items: [MediaItem]) -> MediaItem {
        items.max { a, b in
            let pa = a.width * a.height, pb = b.width * b.height
            if pa != pb { return pa < pb }
            if a.byteSize != b.byteSize { return a.byteSize < b.byteSize }
            if a.isFavorite != b.isFavorite { return !a.isFavorite }
            return a.importedAt > b.importedAt
        } ?? items[0]
    }

    // MARK: - Background part

    struct SimilarityInput: Sendable {
        let id: UUID
        let createdAt: Date
        let isVideo: Bool
        let duration: Double
        let aspect: Double
        let thumbnail: URL
        let cachedPrint: Data?
    }

    struct SimilarityOutput: Sendable {
        var clusters: [[UUID]] = []
        var newPrints: [UUID: Data] = [:]
    }

    final class SimilarityProgress: @unchecked Sendable {
        private let handler: @Sendable (Double) -> Void
        private let lock = NSLock()
        private var last = Date.distantPast
        init(_ handler: @escaping @Sendable (Double) -> Void) { self.handler = handler }

        func report(_ value: Double) {
            lock.lock()
            let now = Date()
            let emit = now.timeIntervalSince(last) > 0.2 || value >= 1
            if emit { last = now }
            lock.unlock()
            if emit { handler(value) }
        }
    }

    nonisolated private static func findSimilar(_ inputs: [SimilarityInput], keyData: Data,
                                                report: SimilarityProgress) -> SimilarityOutput {
        let key = SymmetricKey(data: keyData)
        var output = SimilarityOutput()
        var prints: [VNFeaturePrintObservation?] = []
        prints.reserveCapacity(inputs.count)

        // Feature prints (60% of the progress bar).
        for (index, input) in inputs.enumerated() {
            autoreleasepool {
                if let data = input.cachedPrint, let print = unarchive(data) {
                    prints.append(print)
                } else if let print = makePrint(input.thumbnail, key: key) {
                    prints.append(print)
                    if let data = try? NSKeyedArchiver.archivedData(withRootObject: print, requiringSecureCoding: true) {
                        output.newPrints[input.id] = data
                    }
                } else {
                    prints.append(nil)
                }
            }
            report.report(0.6 * Double(index + 1) / Double(max(inputs.count, 1)))
        }

        // Pairwise comparison inside the time window; union-find into clusters.
        var parent = Array(0..<inputs.count)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        for i in 0..<inputs.count {
            guard let a = prints[i] else { continue }
            var compared = 0
            var j = i + 1
            while j < inputs.count, compared < maxNeighbors,
                  inputs[j].createdAt.timeIntervalSince(inputs[i].createdAt) <= window {
                defer { j += 1 }
                guard inputs[j].isVideo == inputs[i].isVideo, let b = prints[j] else { continue }
                if inputs[i].isVideo {
                    guard abs(inputs[i].duration - inputs[j].duration) < 1.0,
                          abs(inputs[i].aspect - inputs[j].aspect) < 0.02 else { continue }
                }
                compared += 1
                var distance: Float = .greatestFiniteMagnitude
                if (try? a.computeDistance(&distance, to: b)) != nil, distance < similarityThreshold {
                    let ra = root(i), rb = root(j)
                    if ra != rb { parent[rb] = ra }
                }
            }
            report.report(0.6 + 0.4 * Double(i + 1) / Double(max(inputs.count, 1)))
        }
        var clusters: [Int: [UUID]] = [:]
        for i in 0..<inputs.count {
            clusters[root(i), default: []].append(inputs[i].id)
        }
        output.clusters = clusters.values.filter { $0.count > 1 }
        return output
    }

    nonisolated private static func makePrint(_ url: URL, key: SymmetricKey) -> VNFeaturePrintObservation? {
        guard let reader = try? EncryptedFileReader(url: url, masterKey: key),
              let data = try? reader.readAll() else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(data: data, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first
    }

    nonisolated private static func unarchive(_ data: Data) -> VNFeaturePrintObservation? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
    }
}
