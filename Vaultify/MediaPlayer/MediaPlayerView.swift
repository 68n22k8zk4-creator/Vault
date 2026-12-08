import SwiftUI
import AVFoundation

/// Full-screen player: controls that hide after 3 s, gestures (left — brightness, right — volume,
/// horizontal — seek, double tap — ±N s), screen lock, speed, tracks, loop, frame capture, PiP.
struct MediaPlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.vaultPalette) private var palette

    @State private var controlsVisible = true
    @State private var isLocked = false
    @State private var showSettings = false
    @State private var hud: HUD?
    @State private var scrubTime: Double?
    @State private var dragMode: DragMode?
    @State private var dragStartValue: Double = 0
    @State private var hideTask: Task<Void, Never>?
    @State private var originalBrightness: CGFloat = 1
    @State private var changedBrightness = false

    private enum DragMode { case brightness, volume, seek }

    private struct HUD: Equatable {
        let symbol: String
        let value: Double?
        let text: String?
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                PlayerLayerView(controller: player)
                    .ignoresSafeArea()

                gestureLayer(size: geometry.size)

                if let hud {
                    hudView(hud)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 70)
                        .transition(.opacity)
                }

                if controlsVisible {
                    if isLocked {
                        lockedOverlay
                    } else {
                        controls
                            .transition(.opacity)
                    }
                }
                HiddenVolumeView().frame(width: 1, height: 1).allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .animation(.easeOut(duration: 0.2), value: controlsVisible)
        .animation(.easeOut(duration: 0.15), value: hud)
        .onAppear {
            originalBrightness = UIScreen.main.brightness
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            if changedBrightness { UIScreen.main.brightness = originalBrightness }
        }
        .sheet(isPresented: $showSettings) {
            PlayerSettingsSheet()
                .presentationDetents([.medium, .large])
                .presentationBackground(palette.background)
        }
    }

    // MARK: - Gestures

    private func gestureLayer(size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { location in
                guard !isLocked else { return }
                let forward = location.x > size.width / 2
                player.skip(by: forward ? player.seekStep : -player.seekStep)
                Haptics.impact(.light)
                flash(HUD(symbol: forward ? "goforward" : "gobackward", value: nil,
                          text: "\(forward ? "+" : "−")\(Int(player.seekStep)) s"))
            }
            .onTapGesture(count: 1) { _ in
                controlsVisible.toggle()
                if controlsVisible { scheduleHide() }
            }
            .gesture(dragGesture(size: size), including: isLocked ? .none : .all)
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if dragMode == nil {
                    let horizontal = abs(value.translation.width) > abs(value.translation.height)
                    if horizontal {
                        dragMode = .seek
                        dragStartValue = player.currentTime
                    } else if value.startLocation.x < size.width / 2 {
                        dragMode = .brightness
                        dragStartValue = Double(UIScreen.main.brightness)
                    } else {
                        dragMode = .volume
                        dragStartValue = Double(VolumeController.shared.volume)
                    }
                }
                switch dragMode {
                case .seek:
                    let span = max(60, min(player.duration, 300))
                    let target = max(0, min(player.duration, dragStartValue + Double(value.translation.width / size.width) * span))
                    scrubTime = target
                    hud = HUD(symbol: value.translation.width >= 0 ? "forward.fill" : "backward.fill", value: nil,
                              text: "\(Formatters.duration(target)) / \(Formatters.duration(player.duration))")
                case .brightness:
                    let level = max(0, min(1, dragStartValue - Double(value.translation.height / (size.height * 0.6))))
                    UIScreen.main.brightness = CGFloat(level)
                    changedBrightness = true
                    hud = HUD(symbol: "sun.max.fill", value: level, text: nil)
                case .volume:
                    let level = max(0, min(1, dragStartValue - Double(value.translation.height / (size.height * 0.6))))
                    VolumeController.shared.volume = Float(level)
                    hud = HUD(symbol: level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", value: level, text: nil)
                case .none:
                    break
                }
            }
            .onEnded { _ in
                if dragMode == .seek, let scrubTime { player.seek(to: scrubTime) }
                dragMode = nil
                scrubTime = nil
                hideHUD(after: 0.6)
            }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            centerButtons
            Spacer()
            bottomBar
        }
        .background(
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.65)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            roundButton("chevron.down", L10n.Player.minimize) { player.minimize() }
            VStack(alignment: .leading, spacing: 1) {
                Text(player.item?.name ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let item = player.item {
                    Text(verbatim: "\(item.height > 0 ? "\(item.height)p · " : "")\(Formatters.bytes(item.byteSize))")
                        .font(.mono(11))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            if player.isPictureInPicturePossible {
                roundButton("pip.enter", L10n.Player.pip) { player.togglePictureInPicture() }
            }
            roundButton("gearshape", L10n.Player.settings) { showSettings = true }
            roundButton("xmark", L10n.Common.cancel) { player.close() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var centerButtons: some View {
        HStack(spacing: 48) {
            Button { player.skip(by: -player.seekStep); scheduleHide() } label: {
                Image(systemName: "gobackward.\(Int(player.seekStep))")
                    .font(.system(size: 30, weight: .regular))
            }
            .accessibilityLabel(L10n.Player.back(Int(player.seekStep)))
            Button { player.togglePlay(); scheduleHide() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(.black.opacity(0.35)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.15), lineWidth: 1))
            }
            .accessibilityLabel(player.isPlaying ? L10n.Player.pause : L10n.Player.play)
            Button { player.skip(by: player.seekStep); scheduleHide() } label: {
                Image(systemName: "goforward.\(Int(player.seekStep))")
                    .font(.system(size: 30, weight: .regular))
            }
            .accessibilityLabel(L10n.Player.forward(Int(player.seekStep)))
        }
        .foregroundStyle(.white)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            PlayerScrubber(
                current: scrubTime ?? player.currentTime,
                duration: max(player.duration, 0.1),
                accent: palette.accent,
                onScrub: { value in scrubTime = value; scheduleHide() },
                onCommit: { value in player.seek(to: value); scrubTime = nil }
            )
            HStack {
                Text(Formatters.duration(scrubTime ?? player.currentTime))
                Spacer()
                Text(verbatim: "−" + Formatters.duration(max(0, player.duration - (scrubTime ?? player.currentTime))))
            }
            .font(.mono(12))
            .foregroundStyle(.white.opacity(0.75))

            HStack(spacing: 0) {
                barButton("lock.open", L10n.Player.lock) {
                    isLocked = true
                    scheduleHide()
                }
                barButton("backward.end.fill", L10n.Player.previous) { player.previous() }
                    .disabled(!player.hasPrevious && player.currentTime < 5)
                Button { player.setRate(nextRate()) } label: {
                    Text(verbatim: Self.rateLabel(player.rate))
                        .font(.mono(13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Capsule().fill(.white.opacity(0.15)))
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(L10n.Player.speed)
                barButton("forward.end.fill", L10n.Player.next) { player.next() }
                    .disabled(!player.hasNext)
                barButton("camera", L10n.Player.captureFrame) { Task { await player.captureFrame() } }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var lockedOverlay: some View {
        VStack {
            Spacer()
            Button {
                isLocked = false
                scheduleHide()
            } label: {
                Label(L10n.Player.unlock, systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Capsule().fill(.black.opacity(0.55)))
            }
            .padding(.bottom, 40)
        }
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .accessibilityLabel(label)
    }

    private func barButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: { action(); scheduleHide() }) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .accessibilityLabel(label)
    }

    // MARK: - HUD

    private func hudView(_ hud: HUD) -> some View {
        HStack(spacing: 10) {
            Image(systemName: hud.symbol)
                .font(.system(size: 14, weight: .semibold))
            if let value = hud.value {
                Capsule()
                    .fill(.white.opacity(0.25))
                    .frame(width: 110, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: 110 * value, height: 4)
                    }
            }
            if let text = hud.text {
                Text(text).font(.mono(13, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule().fill(.black.opacity(0.55)))
    }

    private func flash(_ value: HUD) {
        hud = value
        hideHUD(after: 0.8)
    }

    private func hideHUD(after delay: Double) {
        Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if dragMode == nil { hud = nil }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, player.isPlaying, !showSettings else { return }
            controlsVisible = false
        }
    }

    private func nextRate() -> Float {
        let rates = PlayerController.rates
        let index = rates.firstIndex(of: player.rate) ?? 3
        return rates[(index + 1) % rates.count]
    }

    static func rateLabel(_ rate: Float) -> String {
        rate == rate.rounded() ? String(format: "%.1f×", rate) : String(format: "%g×", rate)
    }
}

/// Thin progress bar with a large touch area.
struct PlayerScrubber: View {
    let current: Double
    let duration: Double
    let accent: Color
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let fraction = max(0, min(1, current / duration))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: isDragging ? 6 : 4)
                Capsule().fill(accent).frame(width: width * fraction, height: isDragging ? 6 : 4)
                Circle()
                    .fill(.white)
                    .frame(width: isDragging ? 18 : 13, height: isDragging ? 18 : 13)
                    .offset(x: width * fraction - (isDragging ? 9 : 6.5))
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        onScrub(max(0, min(1, value.location.x / width)) * duration)
                    }
                    .onEnded { value in
                        isDragging = false
                        onCommit(max(0, min(1, value.location.x / width)) * duration)
                    }
            )
            .animation(.easeOut(duration: 0.12), value: isDragging)
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel(Formatters.duration(current))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onCommit(min(duration, current + 10))
            case .decrement: onCommit(max(0, current - 10))
            @unknown default: break
            }
        }
    }
}

/// Speed, audio track, subtitles, loop, queue.
struct PlayerSettingsSheet: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        @Bindable var player = player
        NavigationStack {
            List {
                Section(L10n.Player.speed) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PlayerController.rates, id: \.self) { rate in
                                let selected = player.rate == rate
                                Button { player.setRate(rate) } label: {
                                    Text(verbatim: MediaPlayerView.rateLabel(rate))
                                        .font(.mono(13, weight: .semibold))
                                        .foregroundStyle(selected ? .white : palette.textPrimary)
                                        .padding(.horizontal, 12)
                                        .frame(height: 34)
                                        .background(Capsule().fill(selected ? palette.accent : palette.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .listRowBackground(palette.surface)

                if player.audioTracks.count > 1 {
                    Section(L10n.Player.audioTrack) {
                        ForEach(player.audioTracks) { track in
                            checkRow(track.title, selected: player.selectedAudioID == track.id) { player.selectAudio(track) }
                        }
                    }
                    .listRowBackground(palette.surface)
                }

                if !player.subtitleTracks.isEmpty {
                    Section(L10n.Player.subtitles) {
                        checkRow(L10n.Player.subtitlesOff, selected: player.selectedSubtitleID == nil) { player.selectSubtitle(nil) }
                        ForEach(player.subtitleTracks) { track in
                            checkRow(track.title, selected: player.selectedSubtitleID == track.id) { player.selectSubtitle(track) }
                        }
                    }
                    .listRowBackground(palette.surface)
                }

                Section {
                    Toggle(L10n.Player.loop, isOn: $player.isLooping)
                    Toggle(L10n.Player.autoplayNext, isOn: $player.autoplayNext)
                }
                .listRowBackground(palette.surface)

                if player.queue.count > 1 {
                    Section(L10n.Player.upNext) {
                        ForEach(player.queue, id: \.id) { item in
                            Button { player.play(item, queue: player.queue) } label: {
                                HStack(spacing: 12) {
                                    MediaThumbnail(item: item)
                                        .frame(width: 64, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    Text(item.name)
                                        .font(.subheadline)
                                        .foregroundStyle(item.id == player.item?.id ? palette.accentSoft : palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(Formatters.duration(item.duration))
                                        .font(.mono(12))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                        }
                    }
                    .listRowBackground(palette.surface)
                }
            }
            .vaultListStyle(palette)
            .navigationTitle(L10n.Player.settings)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func checkRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(palette.accentSoft)
                }
            }
        }
    }
}
