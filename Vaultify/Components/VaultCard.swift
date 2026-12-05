import SwiftUI

/// Solid surface card with a hairline border. Glass is reserved for bars that float over content.
struct VaultCardModifier: ViewModifier {
    @Environment(\.vaultPalette) private var palette
    var cornerRadius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background(palette.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 1)
            )
    }
}

/// Floating glass background; falls back to a solid fill when visual effects are reduced.
struct GlassBackground<S: Shape>: View {
    @Environment(\.vaultPalette) private var palette
    let shape: S

    var body: some View {
        if palette.reduceEffects {
            shape.fill(palette.surfaceElevated)
        } else {
            shape
                .fill(.ultraThinMaterial)
                .overlay(shape.fill(palette.surface.opacity(0.55)))
        }
    }
}

extension View {
    func vaultCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(VaultCardModifier(cornerRadius: cornerRadius))
    }

    /// Screen background that fills under the safe areas.
    func vaultScreenBackground(_ palette: VaultPalette) -> some View {
        background(palette.background.ignoresSafeArea())
    }
}
