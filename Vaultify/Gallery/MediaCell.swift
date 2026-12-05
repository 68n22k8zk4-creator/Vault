import SwiftUI

/// Grid tile: thumbnail edge to edge, duration and favorite on a thin shade, selection check.
struct MediaGridCell: View {
    let item: MediaItem
    let isSelecting: Bool
    let isSelected: Bool
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(MediaThumbnail(item: item))
            .overlay(alignment: .bottom) { badges }
            .overlay(alignment: .topTrailing) {
                if isSelecting { selectionMark.padding(6) }
            }
            .overlay {
                if isSelected { palette.accent.opacity(0.18) }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var badges: some View {
        let showDuration = item.kind == .video
        let showGIF = item.kind == .gif
        if showDuration || showGIF || item.isFavorite {
            HStack(spacing: 4) {
                if showDuration {
                    Text(Formatters.duration(item.duration))
                } else if showGIF {
                    Text(verbatim: "GIF")
                }
                Spacer(minLength: 0)
                if item.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10))
                }
            }
            .font(.mono(10.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            )
        }
    }

    private var selectionMark: some View {
        ZStack {
            Circle()
                .fill(isSelected ? palette.accent : Color.black.opacity(0.25))
                .frame(width: 24, height: 24)
            Circle()
                .strokeBorder(.white, lineWidth: 1.5)
                .frame(width: 24, height: 24)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }
}

/// List row: thumbnail, name, size · date, duration.
struct MediaListRow: View {
    let item: MediaItem
    let isSelecting: Bool
    let isSelected: Bool
    @Environment(\.vaultPalette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
            }
            MediaThumbnail(item: item)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.accentSoft)
                    }
                }
                Text(verbatim: "\(Formatters.bytes(item.byteSize)) · \(Formatters.date(item.importedAt, locale: locale))")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if item.kind == .video {
                Text(Formatters.duration(item.duration))
                    .font(.mono(12))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(isSelected ? palette.accent.opacity(0.12) : .clear)
        .contentShape(Rectangle())
    }
}
