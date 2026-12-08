import AVFoundation
import AVKit
import SwiftData
import Observation
import UIKit

/// The one video player of the app. Fullscreen, mini-player and Picture in Picture all show this player,
/// so switching between them never interrupts playback.
@MainActor
@Observable
final class PlayerController {
    enum Mode { case hidden, fullscreen, mini }

    struct TrackOption: Identifiable, Hashable {
        let id: String
        let title: String
    }

    static let rates: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3]

    private enum Keys {
        static let rate = "vaultify.player.rate"
        static let autoplay = "vaultify.player.autoplay"
        static let resume = "vaultify.player.resume"
        static let seekStep = "vaultify.player.seekStep"
    }

    // State
    private(set) var mode: Mode = .hidden
    private(set) var item: MediaItem?
    private(set) var queue: [MediaItem] = []
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var rate: Float = 1
    var isLooping = false
    private(set) var audioTracks: [TrackOption] = []
    private(set) var subtitleTracks: [TrackOption] = []
    private(set) var selectedAudioID: String?
    private(set) var selectedSubtitleID: String?
    private(set) var isPictureInPictureActive = false
    private(set) var isPictureInPicturePossible = false

    // Settings
    var autoplayNext: Bool = true { didSet { UserDefaults.standard.set(autoplayNext, forKey: Keys.autoplay) } }
    var resumePlayback: Bool = true { didSet { UserDefaults.standard.set(resumePlayback, forKey: Keys.resume) } }
    var seekStep: Double = 10 { didSet { UserDefaults.standard.set(seekStep, forKey: Keys.seekStep) } }

    let player = AVPlayer()
    private let repository: MediaRepository
    private let importer: ImportService
    private let toasts: ToastCenter
    @ObservationIgnored private var loader: EncryptedAssetLoader?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var pipPossibleObservation: NSKeyValueObservation?
    @ObservationIgnored private var pipDelegate: PiPDelegate?
    @ObservationIgnored private var mediaGroups: (audio: AVMediaSelectionGroup?, legible: AVMediaSelectionGroup?) = (nil, nil)

    init(repository: MediaRepository, importer: ImportService, toasts: ToastCenter) {
        self.repository = repository
        self.importer = importer
        self.toasts = toasts
        let defaults = UserDefaults.standard
        autoplayNext = defaults.object(forKey: Keys.autoplay) as? Bool ?? true
        resumePlayback = defaults.object(forKey: Keys.resume) as? Bool ?? true
        seekStep = defaults.object(forKey: Keys.seekStep) as? Double ?? 10
        rate = defaults.object(forKey: Keys.rate) as? Float ?? 1
        player.allowsExternalPlayback = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = time.seconds.isFinite ? time.seconds : 0
                self.isPlaying = self.player.timeControlStatus != .paused
            }
        }
    }

    var hasNext: Bool { index.map { $0 + 1 < queue.count } ?? false }
    var hasPrevious: Bool { index.map { $0 > 0 } ?? false }
    private var index: Int? { queue.firstIndex { $0.id == item?.id } }

    // MARK: - Playback

    /// Plays an item; `queue` is the list "Next" walks through (videos only).
    func play(_ item: MediaItem, queue: [MediaItem]) {
        self.queue = queue.filter { $0.kind == .video }
        if !self.queue.contains(where: { $0.id == item.id }) { self.queue.insert(item, at: 0) }
        load(item)
        mode = .fullscreen
    }

    private func load(_ item: MediaItem) {
        savePosition()
        guard let key = repository.security.masterKey else {
            toasts.error(VaultError.vaultLocked)
            return
        }
        do {
            let loader = try EncryptedAssetLoader(fileURL: repository.fileURL(for: item), uti: item.uti, masterKey: key)
            let playerItem = AVPlayerItem(asset: loader.asset)
            playerItem.audioTimePitchAlgorithm = .timeDomain
            self.loader = loader
            self.item = item
            duration = item.duration
            currentTime = 0
            audioTracks = []
            subtitleTracks = []
            player.replaceCurrentItem(with: playerItem)
            observeEnd(of: playerItem)
            activateAudioSession()
            if resumePlayback, item.playbackPosition > 2, item.playbackPosition < item.duration - 3 {
                player.seek(to: CMTime(seconds: item.playbackPosition, preferredTimescale: 600))
            }
            player.defaultRate = rate
            player.play()
            if !repository.security.privateViewing { item.lastViewedAt = Date() }
            Task { await loadTracks(of: loader.asset) }
        } catch {
            toasts.error(error)
        }
    }

    func togglePlay() {
        if player.timeControlStatus == .paused {
            if duration > 0, currentTime >= duration - 0.3 { seek(to: 0) }
            player.play()
        } else {
            player.pause()
            savePosition()
        }
        isPlaying = player.timeControlStatus != .paused
    }

    func pause() {
        player.pause()
        isPlaying = false
        savePosition()
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        currentTime = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        player.defaultRate = newRate
        if player.timeControlStatus != .paused { player.rate = newRate }
        UserDefaults.standard.set(newRate, forKey: Keys.rate)
    }

    func next() {
        guard let index, index + 1 < queue.count else { return }
        load(queue[index + 1])
    }

    func previous() {
        if currentTime > 5 { seek(to: 0); return }
        guard let index, index > 0 else { return }
        load(queue[index - 1])
    }

    func minimize() { mode = .mini }
    func expand() { mode = .fullscreen }

    func close() {
        savePosition()
        player.pause()
        pipController?.stopPictureInPicture()
        player.replaceCurrentItem(with: nil)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        loader = nil
        item = nil
        queue = []
        mode = .hidden
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Locking the vault stops playback, unless Picture in Picture is on (the user chose to keep watching).
    func handleVaultLocked() {
        guard mode != .hidden, !isPictureInPictureActive else { return }
        pause()
    }

    func savePosition() {
        guard let item, currentTime > 0 else { return }
        let position = currentTime >= item.duration - 3 ? 0 : currentTime
        repository.recordPlayback(item, position: position)
    }

    private func observeEnd(of playerItem: AVPlayerItem) {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: playerItem, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isLooping {
                    self.seek(to: 0)
                    self.player.play()
                } else if self.autoplayNext, self.hasNext {
                    self.next()
                } else {
                    self.isPlaying = false
                    if let item = self.item { self.repository.recordPlayback(item, position: 0) }
                }
            }
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    // MARK: - Tracks

    private func loadTracks(of asset: AVAsset) async {
        let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
        mediaGroups = (audio ?? nil, legible ?? nil)
        audioTracks = (audio ?? nil)?.options.map { TrackOption(id: $0.displayName + ($0.extendedLanguageTag ?? ""), title: $0.displayName) } ?? []
        subtitleTracks = (legible ?? nil)?.options.map { TrackOption(id: $0.displayName + ($0.extendedLanguageTag ?? ""), title: $0.displayName) } ?? []
        selectedAudioID = audioTracks.first?.id
        selectedSubtitleID = nil
        if let legible = legible ?? nil {
            player.currentItem?.select(nil, in: legible)
        }
    }

    func selectAudio(_ option: TrackOption) {
        guard let group = mediaGroups.audio,
              let match = group.options.first(where: { $0.displayName + ($0.extendedLanguageTag ?? "") == option.id }) else { return }
        player.currentItem?.select(match, in: group)
        selectedAudioID = option.id
    }

    func selectSubtitle(_ option: TrackOption?) {
        guard let group = mediaGroups.legible else { return }
        let match = option.flatMap { opt in group.options.first { $0.displayName + ($0.extendedLanguageTag ?? "") == opt.id } }
        player.currentItem?.select(match, in: group)
        selectedSubtitleID = option?.id
    }

    // MARK: - Frame capture

    /// Saves the current frame as a new photo in the same folder as the video.
    func captureFrame() async {
        guard let loader, let item else { return }
        let generator = AVAssetImageGenerator(asset: loader.asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        do {
            let (image, _) = try await generator.image(at: CMTime(seconds: currentTime, preferredTimescale: 600))
            guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.92) else { return }
            let temp = repository.storage.newTemporaryURL(extension: "jpg")
            try data.write(to: temp, options: .completeFileProtectionUntilFirstUserAuthentication)
            defer { FileStore.removeIfExists(temp) }
            let base = (item.name as NSString).deletingPathExtension
            let stamp = Formatters.duration(currentTime).replacingOccurrences(of: ":", with: "-")
            try await importer.importSingle(url: temp, name: "\(base)_\(stamp).jpg", folder: item.folder)
            toasts.show(L10n.Player.frameSaved)
        } catch {
            toasts.error(error)
        }
    }

    // MARK: - Picture in Picture

    /// Called by the visible player layer so PiP always starts from what is on screen.
    func attachPictureInPicture(to layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if pipController?.playerLayer === layer { return }
        // Never replace the controller while PiP is on screen (e.g. fullscreen → mini switch).
        if pipController?.isPictureInPictureActive == true { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        let delegate = PiPDelegate(owner: self)
        controller?.delegate = delegate
        pipDelegate = delegate
        pipController = controller
        pipPossibleObservation = controller?.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            let possible = controller.isPictureInPicturePossible
            Task { @MainActor in self?.isPictureInPicturePossible = possible }
        }
    }

    func togglePictureInPicture() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else {
            pipController.startPictureInPicture()
        }
    }
}

extension PlayerController {
    fileprivate func pipDidStart() {
        isPictureInPictureActive = true
        if mode == .fullscreen { mode = .mini }
    }

    fileprivate func pipDidStop() {
        isPictureInPictureActive = false
    }

    fileprivate func pipRestore() {
        mode = .fullscreen
    }
}

/// Picture in Picture callbacks, forwarded to the player on the main actor.
private final class PiPDelegate: NSObject, AVPictureInPictureControllerDelegate {
    weak var owner: PlayerController?

    init(owner: PlayerController) {
        self.owner = owner
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor [weak owner = self.owner] in owner?.pipDidStart() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor [weak owner = self.owner] in owner?.pipDidStop() }
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor [weak owner = self.owner] in
            owner?.pipRestore()
            completionHandler(true)
        }
    }
}
