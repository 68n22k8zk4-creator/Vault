import SwiftUI

/// Thin accent ring used on the lock screen (fills as digits are entered) and for progress.
struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 2.5
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        ZStack {
            Circle()
                .stroke(palette.textPrimary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
