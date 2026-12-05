import SwiftUI

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(palette.accent.opacity(0.12))
                    .frame(width: 88, height: 88)
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(palette.accentSoft)
            }
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity)
    }
}
