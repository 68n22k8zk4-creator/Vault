import SwiftUI

/// Floating mini-player over every Vaultify screen: drag anywhere (snaps to a corner), pinch to resize,
/// tap to expand, play/pause, close.
struct MiniPlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.vaultPalette) private var palette

    @State private var corner: Corner = .bottomTrailing
    @State private var dragOffset: CGSize = .zero
    @State private var scale: CGFloat = 1
    @State private var pinchScale: CGFloat = 1

    private enum Corner { case topLeading, topTrailing, bottomLeading, bottomTrailing }

    private let baseWidth: CGFloat = 210

    var body: some View {
        GeometryReader { geometry in
            let width = baseWidth * min(1.6, max(0.75, scale * pinchScale))
            let height = width * 9 / 16
            card(width: width, height: height)
                .position(position(in: geometry, width: width, height: height))
                .offset(dragOffset)
                .gesture(
                    DragGesture()
                        .onChanged { dragOffset = $0.translation }
                        .onEnded { value in
                            let end = CGPoint(
                                x: position(in: geometry, width: width, height: height).x + value.predictedEndTranslation.width,
                                y: position(in: geometry, width: width, height: height).y + value.predictedEndTranslation.height
                            )
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                corner = nearestCorner(to: end, in: geometry.size)
                                dragOffset = .zero
                            }
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { pinchScale = $0.magnification }
                        .onEnded { _ in
                            scale = min(1.6, max(0.75, scale * pinchScale))
                            pinchScale = 1
                        }
                )
        }
        .ignoresSafeArea(.keyboard)
    }

    private func card(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if player.isPictureInPictureActive {
                ZStack {
                    Color.black
                    Label(L10n.Player.inPiP, systemImage: "pip")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            } else {
                PlayerLayerView(controller: player, gravity: .resizeAspectFill)
                    .onTapGesture { player.expand() }
            }
            VStack {
                HStack {
                    Spacer()
                    smallButton("xmark", L10n.Common.cancel) { player.close() }
                }
                Spacer()
                HStack {
                    smallButton("arrow.up.left.and.arrow.down.right", L10n.Player.expand) { player.expand() }
                    Spacer()
                    smallButton(player.isPlaying ? "pause.fill" : "play.fill",
                                player.isPlaying ? L10n.Player.pause : L10n.Player.play) { player.togglePlay() }
                }
            }
            .padding(6)
            VStack {
                Spacer()
                GeometryReader { bar in
                    Capsule().fill(palette.accent)
                        .frame(width: bar.size.width * CGFloat(player.duration > 0 ? player.currentTime / player.duration : 0), height: 3)
                }
                .frame(height: 3)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }

    private func smallButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.black.opacity(0.5)))
        }
        .accessibilityLabel(label)
    }

    private func position(in geometry: GeometryProxy, width: CGFloat, height: CGFloat) -> CGPoint {
        let insets = geometry.safeAreaInsets
        let margin: CGFloat = 12
        let left = insets.leading + margin + width / 2
        let right = geometry.size.width - insets.trailing - margin - width / 2
        let top = insets.top + margin + height / 2
        let bottom = geometry.size.height - insets.bottom - TabBarMetrics.contentInset - height / 2
        switch corner {
        case .topLeading: return CGPoint(x: left, y: top)
        case .topTrailing: return CGPoint(x: right, y: top)
        case .bottomLeading: return CGPoint(x: left, y: bottom)
        case .bottomTrailing: return CGPoint(x: right, y: bottom)
        }
    }

    private func nearestCorner(to point: CGPoint, in size: CGSize) -> Corner {
        let isLeft = point.x < size.width / 2
        let isTop = point.y < size.height / 2
        switch (isTop, isLeft) {
        case (true, true): return .topLeading
        case (true, false): return .topTrailing
        case (false, true): return .bottomLeading
        case (false, false): return .bottomTrailing
        }
    }
}

/// Shows the full-screen player or the mini-player above the app (below the lock screen).
struct PlayerOverlay: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        ZStack {
            switch player.mode {
            case .fullscreen:
                MediaPlayerView()
                    .transition(.move(edge: .bottom))
            case .mini:
                MiniPlayerView()
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            case .hidden:
                EmptyView()
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: player.mode)
    }
}
