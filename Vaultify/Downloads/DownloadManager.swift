import Foundation
import SwiftData
import Observation
import UniformTypeIdentifiers

/// Queue of browser downloads on a background URLSession: progress, pause/resume, cancel.
/// Finished files wait (plaintext, inside the app container) in `Downloads/` and are encrypted into the
/// vault right away when unlocked, or after the next unlock.
@MainActor
@Observable
final class DownloadManager {
    struct LiveProgress: Equatable {
        var received: Int64
        var expected: Int64
        var fraction: Double { expected > 0 ? Double(received) / Double(expected) : 0 }
    }

    static let sessionIdentifier = "com.vaultify.downloads"
    private static let favoriteKey = "vaultify.downloads.favorite"
    private static let defaultFolderKey = "vaultify.downloads.folder"

    private(set) var progress: [UUID: LiveProgress] = [:]

    private let repository: MediaRepository
    private let importer: ImportService
    private let toasts: ToastCenter
    private let directory: URL
    @ObservationIgnored private var tasks: [UUID: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var sessionDelegate: DownloadSessionDelegate!
    @ObservationIgnored private var session: URLSession!

    init(repository: MediaRepository, importer: ImportService, storage: StorageManager, toasts: ToastCenter) {
        self.repository = repository
        self.importer = importer
        self.toasts = toasts
        directory = storage.url(for: .downloads)
        sessionDelegate = DownloadSessionDelegate(directory: directory)
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration, delegate: sessionDelegate, delegateQueue: nil)
        sessionDelegate.manager = self
        reconnect()
    }

    // MARK: - Settings

    var defaultFolderID: UUID? {
        get { UserDefaults.standard.string(forKey: Self.defaultFolderKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: Self.defaultFolderKey) }
    }

    private var favoriteIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.favoriteKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.favoriteKey) }
    }

    // MARK: - Queue

    /// Adds a download. `headers` carry the page's cookies, referer and user agent so the site sees the same browser.
    @discardableResult
    func enqueue(url: URL, suggestedName: String?, folderID: UUID?, favorite: Bool, headers: [String: String]) -> DownloadRecord {
        let name = Self.fileName(for: url, suggested: suggestedName)
        let record = DownloadRecord(sourceURL: url.absoluteString, fileName: name, targetFolderID: folderID ?? defaultFolderID)
        repository.context.insert(record)
        repository.save()
        if favorite { favoriteIDs.insert(record.id.uuidString) }

        var request = URLRequest(url: url)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        start(record, task: session.downloadTask(with: request))
        toasts.show(L10n.Downloads.added(name), style: .info)
        return record
    }

    func pause(_ record: DownloadRecord) {
        guard let task = tasks[record.id] else { return }
        let resumeURL = directory.appendingPathComponent("\(record.id.uuidString).resume")
        task.cancel { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data {
                    try? data.write(to: resumeURL, options: .atomic)
                    record.resumeDataPath = resumeURL.lastPathComponent
                }
                record.state = .paused
                self.tasks[record.id] = nil
                self.repository.save()
            }
        }
    }

    func resume(_ record: DownloadRecord) {
        guard record.state == .paused || record.state == .failed else { return }
        if let name = record.resumeDataPath,
           let data = try? Data(contentsOf: directory.appendingPathComponent(name)) {
            start(record, task: session.downloadTask(withResumeData: data))
        } else if let url = URL(string: record.sourceURL) {
            start(record, task: session.downloadTask(with: url))
        }
    }

    func cancel(_ record: DownloadRecord) {
        tasks[record.id]?.cancel()
        tasks[record.id] = nil
        record.state = .cancelled
        cleanupFiles(record)
        repository.save()
    }

    func remove(_ record: DownloadRecord) {
        if record.state == .running { cancel(record) }
        cleanupFiles(record)
        progress[record.id] = nil
        favoriteIDs.remove(record.id.uuidString)
        repository.context.delete(record)
        repository.save()
    }

    func clearFinished() {
        let descriptor = FetchDescriptor<DownloadRecord>()
        let records = (try? repository.context.fetch(descriptor)) ?? []
        for record in records where record.state == .completed || record.state == .cancelled || record.state == .failed {
            remove(record)
        }
    }

    private func start(_ record: DownloadRecord, task: URLSessionDownloadTask) {
        task.taskDescription = record.id.uuidString
        tasks[record.id] = task
        record.state = .running
        repository.save()
        task.resume()
    }

    private func cleanupFiles(_ record: DownloadRecord) {
        if let name = record.resumeDataPath {
            FileStore.removeIfExists(directory.appendingPathComponent(name))
            record.resumeDataPath = nil
        }
        FileStore.removeIfExists(pendingURL(for: record))
    }

    // MARK: - Session events (forwarded from the delegate on the main actor)

    func didWrite(id: UUID, received: Int64, expected: Int64) {
        progress[id] = LiveProgress(received: received, expected: expected)
    }

    func didFinish(id: UUID, movedTo url: URL?, error: Error?) {
        tasks[id] = nil
        guard let record = record(with: id) else { return }
        if let url {
            record.receivedBytes = FileStore.fileSize(url)
            record.expectedBytes = record.receivedBytes
            record.state = .completed
            record.resumeDataPath = nil
            repository.save()
            Task { await importIfPossible(record) }
        } else if let error = error as NSError?, error.code == NSURLErrorCancelled {
            // Paused or cancelled by the user: state already set.
        } else {
            record.state = .failed
            repository.save()
            toasts.show(L10n.Downloads.failed(record.fileName), style: .error)
        }
    }

    func sessionFinishedBackgroundEvents() {
        AppDelegate.backgroundSessionCompletion?()
        AppDelegate.backgroundSessionCompletion = nil
    }

    // MARK: - Import into the vault

    /// Called after unlock: encrypts every finished download that is still waiting.
    func processPendingImports() async {
        let descriptor = FetchDescriptor<DownloadRecord>()
        let records = (try? repository.context.fetch(descriptor)) ?? []
        for record in records where record.state == .completed && record.mediaItemID == nil {
            await importIfPossible(record)
        }
    }

    private func importIfPossible(_ record: DownloadRecord) async {
        guard repository.security.masterKey != nil else { return }
        let file = pendingURL(for: record)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let folder = record.targetFolderID.flatMap(folder(with:))
        do {
            let item = try await importer.importSingle(url: file, name: record.fileName, folder: folder)
            if favoriteIDs.contains(record.id.uuidString) {
                item.isFavorite = true
                favoriteIDs.remove(record.id.uuidString)
            }
            record.mediaItemID = item.id
            repository.save()
            FileStore.removeIfExists(file)
            toasts.show(L10n.Downloads.saved(record.fileName))
        } catch {
            toasts.error(error)
        }
    }

    func pendingURL(for record: DownloadRecord) -> URL {
        directory.appendingPathComponent(record.id.uuidString).appendingPathExtension((record.fileName as NSString).pathExtension)
    }

    // MARK: - Helpers

    private func reconnect() {
        session.getAllTasks { [weak self] tasks in
            let pairs = tasks.compactMap { task -> (UUID, URLSessionDownloadTask)? in
                guard let download = task as? URLSessionDownloadTask,
                      let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return nil }
                return (id, download)
            }
            Task { @MainActor in
                guard let self else { return }
                for (id, task) in pairs { self.tasks[id] = task }
                let descriptor = FetchDescriptor<DownloadRecord>()
                let records = (try? self.repository.context.fetch(descriptor)) ?? []
                for record in records where record.state == .running && self.tasks[record.id] == nil {
                    record.state = record.resumeDataPath == nil ? .failed : .paused
                }
                self.repository.save()
            }
        }
    }

    private func record(with id: UUID) -> DownloadRecord? {
        let descriptor = FetchDescriptor<DownloadRecord>(predicate: #Predicate { $0.id == id })
        return try? repository.context.fetch(descriptor).first
    }

    private func folder(with id: UUID) -> Folder? {
        let descriptor = FetchDescriptor<Folder>(predicate: #Predicate { $0.id == id })
        return try? repository.context.fetch(descriptor).first
    }

    static func fileName(for url: URL, suggested: String?) -> String {
        var name = (suggested?.isEmpty == false ? suggested! : url.lastPathComponent)
            .replacingOccurrences(of: "/", with: "_")
        if name.isEmpty || name == "/" { name = "download" }
        if (name as NSString).pathExtension.isEmpty {
            name += ".bin"
        }
        return name
    }
}

/// URLSession delegate (background queue). Moves the finished file synchronously — iOS deletes it on return —
/// then hands events to the manager on the main actor.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
    weak var manager: DownloadManager?
    private let directory: URL

    init(directory: URL) {
        self.directory = directory
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor [weak manager = self.manager] in
            manager?.didWrite(id: id, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            Task { @MainActor [weak manager = self.manager] in
                manager?.didFinish(id: id, movedTo: nil, error: URLError(.badServerResponse))
            }
            return
        }
        let suggested = downloadTask.response?.suggestedFilename
        let ext = (suggested as NSString?)?.pathExtension ?? ""
        let destination = directory.appendingPathComponent(id.uuidString).appendingPathExtension(ext)
        do {
            try FileStore.ensureParentExists(of: destination)
            FileStore.removeIfExists(destination)
            try FileManager.default.moveItem(at: location, to: destination)
            Task { @MainActor [weak manager = self.manager] in
                manager?.adoptFinishedFile(id: id, at: destination, suggestedName: suggested)
            }
        } catch {
            Task { @MainActor [weak manager = self.manager] in
                manager?.didFinish(id: id, movedTo: nil, error: error)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor [weak manager = self.manager] in
            manager?.didFinish(id: id, movedTo: nil, error: error)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [weak manager = self.manager] in
            manager?.sessionFinishedBackgroundEvents()
        }
    }
}

extension DownloadManager {
    /// The delegate stored the file under the server's extension; align the record's name and path with it.
    func adoptFinishedFile(id: UUID, at url: URL, suggestedName: String?) {
        guard let record = record(with: id) else { return }
        let serverExt = url.pathExtension
        if !serverExt.isEmpty, (record.fileName as NSString).pathExtension.lowercased() != serverExt.lowercased() {
            let base = (record.fileName as NSString).deletingPathExtension
            if (record.fileName as NSString).pathExtension == "bin" || (record.fileName as NSString).pathExtension.isEmpty {
                record.fileName = "\(base).\(serverExt)"
            }
        }
        let expected = pendingURL(for: record)
        if expected != url {
            FileStore.removeIfExists(expected)
            try? FileManager.default.moveItem(at: url, to: expected)
        }
        didFinish(id: id, movedTo: expected, error: nil)
    }
}
