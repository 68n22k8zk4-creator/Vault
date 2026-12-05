import SwiftUI

/// Gallery → "Duplicates" chip: every duplicate found, scanned automatically. Tap one to compare it with
/// the original and answer "Delete the duplicate?".
struct DuplicatePairsSection: View {
    let columns: Int
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @State private var opened: DuplicatePair?

    var body: some View {
        if let scanner = services?.duplicates {
            content(scanner)
                .task { await scanner.scanIfNeeded() }
                .sheet(item: $opened) { pair in
                    DuplicateCompareSheet(pair: pair)
                }
        }
    }

    @ViewBuilder
    private func content(_ scanner: DuplicateScanner) -> some View {
        let pairs = scanner.pairs
        if scanner.isScanning {
            VStack(spacing: 12) {
                ProgressRing(progress: scanner.progress, lineWidth: 4)
                    .frame(width: 56, height: 56)
                Text(L10n.Duplicates.scanning)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else if pairs.isEmpty {
            EmptyStateView(symbol: "checkmark.seal", title: L10n.Duplicates.noneTitle, message: L10n.Duplicates.noneMessage)
                .padding(.top, 30)
        } else {
            Text(L10n.Duplicates.tapToCompare(pairs.count))
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            let count = min(max(columns, 2), 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: count), spacing: 2) {
                ForEach(pairs) { pair in
                    MediaGridCell(item: pair.duplicate, isSelecting: false, isSelected: false)
                        .overlay(alignment: .topLeading) {
                            Text(pair.kind == .exact ? L10n.Duplicates.badgeCopy : L10n.Duplicates.badgeSimilar)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(pair.kind == .exact ? VaultPalette.danger : VaultPalette.warning))
                                .padding(5)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.selection()
                            opened = pair
                        }
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

/// Original on top, duplicate below, then the question.
struct DuplicateCompareSheet: View {
    let pair: DuplicatePair
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    card(pair.original, title: L10n.Duplicates.original, tint: VaultPalette.success)
                    card(pair.duplicate, title: pair.kind == .exact ? L10n.Duplicates.badgeCopy : L10n.Duplicates.badgeSimilar,
                         tint: pair.kind == .exact ? VaultPalette.danger : VaultPalette.warning)
                    if pair.kind == .similar {
                        Text(L10n.Duplicates.similarNote)
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) { question }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(L10n.Duplicates.compareTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel) { dismiss() }
                }
            }
        }
        .presentationBackground(palette.background)
    }

    private var question: some View {
        VStack(spacing: 10) {
            Text(L10n.Duplicates.deleteQuestion)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            HStack(spacing: 10) {
                Button(L10n.Duplicates.no) {
                    services?.duplicates.ignore(pair)
                    dismiss()
                }
                .buttonStyle(.vaultSecondary)
                Button(L10n.Duplicates.yesDelete, role: .destructive) {
                    services?.duplicates.deleteDuplicate(pair)
                    services?.toasts.show(L10n.Duplicates.movedToTrash, style: .info)
                    Haptics.success()
                    dismiss()
                }
                .buttonStyle(.vaultPrimary)
            }
            Button(L10n.Duplicates.deleteOriginalInstead) {
                services?.duplicates.deleteOriginal(pair)
                services?.toasts.show(L10n.Duplicates.movedToTrash, style: .info)
                dismiss()
            }
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
        }
        .padding(16)
        .background(.ultraThinMaterial)
    }

    private func card(_ item: MediaItem, title: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MediaThumbnail(item: item)
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Text(title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(tint))
                        .padding(8)
                }
            Text(item.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            Text(details(item))
                .font(.mono(12))
                .foregroundStyle(palette.textSecondary)
        }
        .padding(12)
        .vaultCard()
    }

    private func details(_ item: MediaItem) -> String {
        var parts: [String] = []
        if item.width > 0 { parts.append("\(item.width)×\(item.height)") }
        parts.append(Formatters.bytes(item.byteSize))
        if item.duration > 0 { parts.append(Formatters.duration(item.duration)) }
        if let folder = item.folder { parts.append(folder.name) }
        return parts.joined(separator: " · ")
    }
}
