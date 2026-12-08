import SwiftUI
import SwiftData
import Observation
import CryptoKit

enum BackupPartSize: String, CaseIterable, Identifiable {
    case gb2, gb4, gb10, single

    var id: String { rawValue }

    /// Slightly under the binary size so parts fit FAT32 / exFAT drives (4 GB file limit).
    var bytes: Int64? {
        switch self {
        case .gb2: return 2_000_000_000
        case .gb4: return 4_000_000_000
        case .gb10: return 10_000_000_000
        case .single: return nil
        }
    }

    var title: String {
        switch self {
        case .gb2: return L10n.Backup.part2GB
        case .gb4: return L10n.Backup.part4GB
        case .gb10: return L10n.Backup.part10GB
        case .single: return L10n.Backup.partNone
        }
    }
}

enum RestoreMode: String, Identifiable, CaseIterable {
    /// Adds what is missing; nothing existing is touched.
    case merge
    /// The vault becomes exactly the backup (current files are removed after a successful restore).
    case replace

    var id: String { rawValue }
}

/// Creates, verifies and restores `.vlt` backups. Heavy work runs in detached tasks; the vault key is
/// handed over as bytes and the backup password never leaves memory.
@MainActor
@Observable
final class BackupManager {
    enum Phase: Equatable {
        case preparing
        case writing
        case verifying
        case unpacking
        case applying
    }

    struct Job: Equatable {
        var phase: Phase
        var done: Int64 = 0
        var total: Int64 = 0
        var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    }

    struct Outcome {
        var urls: [URL]
        var needsExport: Bool
        var verified: Bool
        var record: BackupRecord
        /// Parts were handed over one by one because the iPhone had too little space.
        var lowSpace = false
    }

    /// A finished part waiting to be saved by the user (low-space mode).
    struct PendingPart: Identifiable, Equatable {
        let url: URL
        let index: Int
        var id: Int { index }
        var number: Int { index + 1 }
    }

    private enum Keys {
        static let partSize = "vaultify.backup.partSize"
        static let includeHistory = "vaultify.backup.includeHistory"
        static let verifyAfter = "vaultify.backup.verifyAfter"
        static let destination = "vaultify.backup.destination"
        static let lastBackupAt = "vaultify.backup.lastAt"
        static let itemsAtLastBackup = "vaultify.backup.lastItems"
        static let trackingSince = "vaultify.backup.since"
    }

    static let reminderDays = 14
    static let reminderNewFiles = 100
    static let minimumPasswordLength = 8

    private let storage: StorageManager
    private let repository: MediaRepository
    private let thumbnails: ThumbnailService
    private let folderLocks: FolderLockStore
    private let security: SecurityManager
    private let toasts: ToastCenter
    private let defaults = UserDefaults.standard

    private(set) var job: Job?
    private(set) var pendingPart: PendingPart?
    @ObservationIgnored private var cancellation: BackupCancellation?
    @ObservationIgnored private var gate: HandoffGate?
    /// Theme settings restored from a backup are handed to the app's ThemeManager.
    @ObservationIgnored var onSettingsRestored: (([String: String]) -> Void)?
    /// Backup files opened from another app ("Open in Vaultify"), waiting for the restore sheet.
    var pendingRestoreURLs: [URL] = []

    var partSize: BackupPartSize = .gb2 {
        didSet { defaults.set(partSize.rawValue, forKey: Keys.partSize) }
    }

    var includeHistory: Bool = false {
        didSet { defaults.set(includeHistory, forKey: Keys.includeHistory) }
    }

    var verifyAfterCreate: Bool = true {
        didSet { defaults.set(verifyAfterCreate, forKey: Keys.verifyAfter) }
    }

    private(set) var destinationName: String?
    private(set) var lastBackupAt: Date?

    init(storage: StorageManager, repository: MediaRepository, thumbnails: ThumbnailService,
         folderLocks: FolderLockStore, security: SecurityManager, toasts: ToastCenter) {
        self.storage = storage
        self.repository = repository
        self.thumbnails = thumbnails
        self.folderLocks = folderLocks
        self.security = security
        self.toasts = toasts
        partSize = defaults.string(forKey: Keys.partSize).flatMap(BackupPartSize.init(rawValue:)) ?? .gb2
        includeHistory = defaults.bool(forKey: Keys.includeHistory)
        verifyAfterCreate = defaults.object(forKey: Keys.verifyAfter) as? Bool ?? true
        lastBackupAt = defaults.object(forKey: Keys.lastBackupAt) as? Date
        if defaults.object(forKey: Keys.trackingSince) == nil {
            defaults.set(Date(), forKey: Keys.trackingSince)
        }
        destinationName = resolveDestination()?.lastPathComponent
    }

    var isRunning: Bool { job != nil }

    // MARK: - Reminder

    var newItemsSinceBackup: Int {
        max(0, currentItemCount - defaults.integer(forKey: Keys.itemsAtLastBackup))
    }

    /// Shown as a dot on Settings and a card in the backup screen. Stored (not computed) so the
    /// tab bar doesn't run a database count on every redraw; see `refreshReminder()`.
    private(set) var isReminderDue = false

    /// Called on unlock, after imports and after backups.
    func refreshReminder() {
        let count = currentItemCount
        let newItems = max(0, count - defaults.integer(forKey: Keys.itemsAtLastBackup))
        let since = lastBackupAt ?? (defaults.object(forKey: Keys.trackingSince) as? Date) ?? Date()
        let due = count > 0 && (newItems >= Self.reminderNewFiles
            || Date().timeIntervalSince(since) > Double(Self.reminderDays) * 86_400)
        if due != isReminderDue { isReminderDue = due }
    }

    private var currentItemCount: Int {
        let descriptor = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.trashedAt == nil })
        return (try? repository.context.fetchCount(descriptor)) ?? 0
    }

    // MARK: - Destination folder

    func setDestination(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            toasts.show(L10n.Backup.errorDestination, style: .error)
            return
        }
        defaults.set(data, forKey: Keys.destination)
        destinationName = url.lastPathComponent
    }

    func clearDestination() {
        defaults.removeObject(forKey: Keys.destination)
        destinationName = nil
    }

    private func resolveDestination() -> URL? {
        guard let data = defaults.data(forKey: Keys.destination) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: Keys.destination)
        }
        return url
    }

    var records: [BackupRecord] {
        let descriptor = FetchDescriptor<BackupRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? repository.context.fetch(descriptor)) ?? []
    }

    func deleteRecord(_ record: BackupRecord) {
        repository.context.delete(record)
        repository.save()
    }

    func cancel() {
        cancellation?.cancel()
        gate?.cancel()
        pendingPart = nil
    }

    /// The user saved the pending part (or chose to continue): it is deleted here and writing resumes.
    func partSaved() {
        if let part = pendingPart { FileStore.removeIfExists(part.url) }
        pendingPart = nil
        gate?.resume()
    }

    /// Space a low-space backup needs on this iPhone: one part plus a margin.
    static let lowSpaceMargin: Int64 = 300 << 20

    /// Clears the pending restore; copies iOS placed in our container ("Open in") are removed.
    func discardPendingRestore() {
        let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path
        for url in pendingRestoreURLs where url.standardizedFileURL.path.hasPrefix(home) {
            FileStore.removeIfExists(url)
        }
        pendingRestoreURLs = []
    }

    // MARK: - Create

    /// Writes a backup to the chosen folder, or to app storage for "Save to Files" when no folder is set.
    func createBackup(password: String) async -> Outcome? {
        guard !isRunning, let key = security.masterKey else { return nil }
        let keyData = VaultCrypto.keyData(key)
        job = Job(phase: .preparing)
        let token = BackupCancellation()
        cancellation = token
        let activity = beginActivity()
        defer {
            endActivity(activity)
            job = nil
            cancellation = nil
        }

        let (sources, summary, manifest) = snapshot()
        let destination = resolveDestination()
        let directory: URL
        var scoped = false
        if let destination {
            scoped = destination.startAccessingSecurityScopedResource()
            directory = destination
        } else {
            directory = storage.url(for: .backups).appendingPathComponent("Outgoing", isDirectory: true)
            storage.clearOutgoingBackups()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { if scoped { destination?.stopAccessingSecurityScopedResource() } }

        // Not enough room for the whole backup on this iPhone: write it part by part and let the user
        // move each finished part to Files / a cloud app (Google Drive, Dropbox, TeraBox…) before the next.
        var partBytes = partSize.bytes
        var lowSpace = false
        if destination == nil, let free = DiskSpace.availableBytes(), free < summary.plainBytes + 64 << 20 {
            let room = free - Self.lowSpaceMargin
            guard room >= 300 << 20 else {
                toasts.show(L10n.Backup.noSpaceAtAll, style: .error)
                return nil
            }
            partBytes = min(partBytes ?? room, room)
            lowSpace = true
        }

        let baseName = Self.baseName(for: Date())
        job = Job(phase: .writing, total: summary.plainBytes)
        let progress = progressHandler()

        var handOff: ((URL, Int) throws -> Void)?
        if lowSpace {
            let gate = HandoffGate()
            self.gate = gate
            let present = Self.makePartPresenter(owner: self)
            handOff = { url, index in try gate.wait(url: url, index: index, present: present) }
        }
        defer { gate = nil; pendingPart = nil }

        let result: BackupEngine.ExportResult
        do {
            let handOffBlock = handOff
            result = try await Task.detached(priority: .userInitiated) {
                try BackupEngine.export(
                    sources: sources, summary: summary, manifest: manifest, keyData: keyData,
                    directory: directory, baseName: baseName, password: password, partSize: partBytes,
                    cancel: token, handOff: handOffBlock, progress: progress
                )
            }.value
        } catch {
            report(error)
            return nil
        }

        var verified = false
        // Low-space parts have already left the iPhone, so they can be checked later from where they were saved.
        if verifyAfterCreate && !lowSpace {
            job = Job(phase: .verifying, total: summary.plainBytes)
            let urls = result.urls
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try BackupEngine.verify(urls: urls, password: password, cancel: token, progress: progress)
                }.value
                verified = true
            } catch VLT.Failure.cancelled {
                // The backup itself is complete; only the check was skipped.
            } catch {
                report(error)
                urls.forEach(FileStore.removeIfExists)
                return nil
            }
        }

        let record = BackupRecord(
            id: result.backupID, fileCount: result.itemCount, byteSize: result.byteSize,
            partCount: result.partCount, destinationName: destination?.lastPathComponent ?? L10n.Backup.savedToFiles,
            verified: verified
        )
        repository.context.insert(record)
        repository.save()
        lastBackupAt = Date()
        defaults.set(lastBackupAt, forKey: Keys.lastBackupAt)
        defaults.set(currentItemCount, forKey: Keys.itemsAtLastBackup)
        refreshReminder()
        Haptics.success()
        return Outcome(urls: result.urls, needsExport: destination == nil, verified: verified, record: record, lowSpace: lowSpace)
    }

    /// Called after the user saved (or dismissed) the outgoing files.
    func finishExport() {
        storage.clearOutgoingBackups()
    }

    static func baseName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return "Vaultify_\(formatter.string(from: date))"
    }

    /// Database snapshot + list of encrypted files, taken on the main actor before streaming.
    private func snapshot() -> ([BackupSource], BackupSummary, BackupManifest) {
        let context = repository.context
        let items = (try? context.fetch(FetchDescriptor<MediaItem>())) ?? []
        let folders = (try? context.fetch(FetchDescriptor<Folder>())) ?? []
        var manifest = BackupManifest()
        manifest.items = items.map(BackupManifest.Item.init)
        manifest.folders = folders.map(BackupManifest.FolderRecord.init)
        manifest.categories = ((try? context.fetch(FetchDescriptor<MediaCategory>())) ?? []).map(BackupManifest.Category.init)
        manifest.playlists = ((try? context.fetch(FetchDescriptor<Playlist>())) ?? []).map(BackupManifest.PlaylistRecord.init)
        manifest.bookmarks = ((try? context.fetch(FetchDescriptor<Bookmark>())) ?? []).map(BackupManifest.BookmarkRecord.init)
        if includeHistory {
            manifest.history = ((try? context.fetch(FetchDescriptor<HistoryEntry>())) ?? []).map(BackupManifest.HistoryRecord.init)
        }
        manifest.settings = ThemeManager.storedSettings()
        manifest.folderLocks = folderLocks.exportData()

        var sources: [BackupSource] = []
        var bytes: Int64 = 0
        for item in items {
            sources.append(BackupSource(relativePath: item.relativePath, url: storage.absoluteURL(forRelativePath: item.relativePath)))
            bytes += item.byteSize
            if let thumb = item.thumbnailPath {
                sources.append(BackupSource(relativePath: thumb, url: storage.absoluteURL(forRelativePath: thumb)))
            }
        }
        let summary = BackupSummary(
            backupID: UUID(), createdAt: Date(), appVersion: Bundle.main.versionString,
            schemaVersion: 1, itemCount: items.count, folderCount: folders.count,
            fileCount: sources.count, plainBytes: bytes, includesHistory: includeHistory
        )
        return (sources, summary, manifest)
    }

    // MARK: - Inspect / verify / restore

    /// Reads only the header and summary — quick password check and "what's inside".
    func inspect(urls: [URL], password: String) async throws -> BackupSummary {
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer { zip(urls, scoped).forEach { if $1 { $0.stopAccessingSecurityScopedResource() } } }
        return try await Task.detached(priority: .userInitiated) {
            try BackupEngine.peek(urls: urls, password: password)
        }.value
    }

    /// Reads every byte of the backup and checks all checksums; nothing is written.
    func verify(urls: [URL], password: String) async -> Bool {
        guard !isRunning else { return false }
        let token = BackupCancellation()
        cancellation = token
        job = Job(phase: .verifying)
        let activity = beginActivity()
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer {
            zip(urls, scoped).forEach { if $1 { $0.stopAccessingSecurityScopedResource() } }
            endActivity(activity)
            job = nil
            cancellation = nil
        }
        let progress = progressHandler()
        do {
            _ = try await Task.detached(priority: .userInitiated) {
                try BackupEngine.verify(urls: urls, password: password, cancel: token, progress: progress)
            }.value
            toasts.show(L10n.Backup.verifyOK, style: .success)
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Unpacks into a staging folder, checks everything, then applies in one step.
    /// Current data is only replaced after the whole backup was read and verified.
    func restore(urls: [URL], password: String, mode: RestoreMode, expectedBytes: Int64) async -> Int? {
        guard !isRunning, let key = security.masterKey else { return nil }
        let needed = expectedBytes + 128 << 20
        if let free = DiskSpace.availableBytes(), free < needed {
            toasts.show(VaultError.insufficientSpace(needed: needed, available: free).localizedDescription, style: .error)
            return nil
        }
        let keyData = VaultCrypto.keyData(key)
        let token = BackupCancellation()
        cancellation = token
        job = Job(phase: .unpacking, total: expectedBytes)
        let activity = beginActivity()
        let staging = storage.url(for: .backups).appendingPathComponent("restore-\(UUID().uuidString)", isDirectory: true)
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer {
            zip(urls, scoped).forEach { if $1 { $0.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.removeItem(at: staging)
            endActivity(activity)
            job = nil
            cancellation = nil
        }
        let progress = progressHandler()

        let result: BackupEngine.ReadResult
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            result = try await Task.detached(priority: .userInitiated) {
                try BackupEngine.unpack(urls: urls, password: password, keyData: keyData, staging: staging,
                                        cancel: token, progress: progress)
            }.value
        } catch {
            report(error)
            return nil
        }

        job = Job(phase: .applying)
        do {
            let restorer = BackupRestorer(storage: storage, context: repository.context, staging: staging)
            let added = try mode == .replace ? restorer.replace(with: result) : restorer.merge(result)
            folderLocks.restore(from: result.manifest.folderLocks, replace: mode == .replace)
            if mode == .replace {
                onSettingsRestored?(result.manifest.settings)
                security.concealHidden()
            }
            thumbnails.purgeCache()
            // The restorer saves through the context directly; tell the screens the library changed.
            repository.changes.bump()
            refreshReminder()
            Haptics.success()
            return added
        } catch {
            report(error)
            return nil
        }
    }

    // MARK: - Helpers

    private func progressHandler() -> BackupEngine.Progress {
        Self.makeProgress(owner: self)
    }

    private nonisolated static func makePartPresenter(owner: BackupManager) -> @Sendable @MainActor (URL, Int) -> Void {
        { [weak owner] url, index in
            owner?.pendingPart = PendingPart(url: url, index: index)
            Haptics.success()
        }
    }

    /// Built outside the main actor: it is called from the background job.
    private nonisolated static func makeProgress(owner: BackupManager) -> BackupEngine.Progress {
        let throttle = ProgressThrottle()
        return { [weak owner] done, total in
            guard throttle.shouldEmit(done: done, total: total) else { return }
            Task { @MainActor in
                guard let owner, var job = owner.job else { return }
                job.done = done
                job.total = max(total, done)
                owner.job = job
            }
        }
    }

    private func report(_ error: Error) {
        if case VLT.Failure.cancelled = error {
            toasts.show(L10n.Backup.cancelled, style: .info)
        } else {
            Log.storage.error("Backup failed: \(error.localizedDescription, privacy: .public)")
            toasts.show(error.localizedDescription, style: .error)
        }
    }

    /// Keeps the screen on and asks iOS for extra time if the app goes to the background.
    private func beginActivity() -> UIBackgroundTaskIdentifier {
        UIApplication.shared.isIdleTimerDisabled = true
        var identifier = UIBackgroundTaskIdentifier.invalid
        identifier = UIApplication.shared.beginBackgroundTask(withName: "vaultify.backup") { [weak self] in
            self?.cancellation?.cancel()
        }
        return identifier
    }

    private func endActivity(_ identifier: UIBackgroundTaskIdentifier) {
        UIApplication.shared.isIdleTimerDisabled = false
        if identifier != .invalid {
            UIApplication.shared.endBackgroundTask(identifier)
        }
    }
}

/// Low-space backups: the writing thread waits here while the user saves a finished part elsewhere.
final class HandoffGate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var cancelled = false

    /// Called on the writing thread. `present` runs on the main actor and shows the part to the user.
    func wait(url: URL, index: Int, present: @escaping @Sendable @MainActor (URL, Int) -> Void) throws {
        Task { @MainActor in present(url, index) }
        semaphore.wait()
        lock.lock(); defer { lock.unlock() }
        if cancelled { throw VLT.Failure.cancelled }
    }

    func resume() { semaphore.signal() }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
        semaphore.signal()
    }
}

/// Limits progress updates to a few per second.
final class ProgressThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast

    func shouldEmit(done: Int64, total: Int64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        guard done >= total || now.timeIntervalSince(last) > 0.15 else { return false }
        last = now
        return true
    }
}
