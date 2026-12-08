import SwiftUI

/// Exact copies and similar shots, grouped. The suggested copy to keep is marked; tap another to keep it instead.
/// Removing moves the other copies to the trash (restorable) after confirmation.
struct DuplicatesView: View {
    @Environment(\.services) private var services
    @Environment(\.vaultPalette) private var palette
    @State private var confirmAll = false
    @State private var pendingGroup: DuplicateGroup?

    var body: some View {
        Group {
            if let scanner = services?.duplicates {
                content(scanner)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(L10n.Duplicates.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func content(_ scanner: DuplicateScanner) -> some View {
        if scanner.isScanning {
            VStack(spacing: 14) {
                ProgressRing(progress: scanner.progress, lineWidth: 5)
                    .frame(width: 80, height: 80)
                Text(L10n.Duplicates.scanning)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !scanner.hasScanned {
            intro(scanner)
        } else if scanner.groups.isEmpty {
            EmptyStateView(symbol: "checkmark.seal", title: L10n.Duplicates.noneTitle, message: L10n.Duplicates.noneMessage)
                .toolbar { rescan(scanner) }
        } else {
            results(scanner)
        }
    }

    private func intro(_ scanner: DuplicateScanner) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "square.on.square.dashed")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(palette.accentSoft)
            Text(L10n.Duplicates.introTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Text(L10n.Duplicates.introMessage)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            Button(L10n.Duplicates.scan) {
                Task { await scanner.scan() }
            }
            .buttonStyle(.vaultPrimary)
            .padding(.top, 6)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func results(_ scanner: DuplicateScanner) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Duplicates.summary(scanner.groups.count))
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        Text(L10n.Duplicates.canFree(Formatters.bytes(scanner.totalRemovableBytes)))
                            .font(.footnote)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Button(L10n.Duplicates.cleanAll) { confirmAll = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 4)

                section(L10n.Duplicates.exact, scanner.exactGroups, scanner: scanner)
                section(L10n.Duplicates.similar, scanner.similarGroups, scanner: scanner)

                Text(L10n.Duplicates.footer)
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.bottom, TabBarMetrics.contentInset)
            }
            .padding(16)
        }
        .toolbar { rescan(scanner) }
        .confirmationDialog(L10n.Duplicates.trashCopiesTitle(scanner.groups.reduce(0) { $0 + $1.removable.count }),
                            isPresented: $confirmAll, titleVisibility: .visible) {
            Button(L10n.Duplicates.moveToTrash, role: .destructive) { scanner.trashAll() }
        } message: {
            Text(L10n.Duplicates.trashNote)
        }
        .confirmationDialog(
            L10n.Duplicates.trashCopiesTitle(pendingGroup?.removable.count ?? 0),
            isPresented: Binding(get: { pendingGroup != nil }, set: { if !$0 { pendingGroup = nil } }),
            titleVisibility: .visible,
            presenting: pendingGroup
        ) { group in
            Button(L10n.Duplicates.moveToTrash, role: .destructive) { scanner.trashDuplicates(in: group.id) }
        } message: { _ in
            Text(L10n.Duplicates.trashNote)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ groups: [DuplicateGroup], scanner: DuplicateScanner) -> some View {
        if !groups.isEmpty {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 4)
                .padding(.top, 6)
            ForEach(groups) { group in
                groupCard(group, scanner: scanner)
            }
        }
    }

    private func groupCard(_ group: DuplicateGroup, scanner: DuplicateScanner) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(group.items) { item in
                        tile(item, isKept: item.id == group.keepID)
                            .onTapGesture {
                                Haptics.selection()
                                scanner.setKeep(item.id, in: group.id)
                            }
                    }
                }
            }
            HStack {
                Text(L10n.Duplicates.groupDetail(group.items.count, Formatters.bytes(group.removableBytes)))
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button(L10n.Duplicates.keepOne) { pendingGroup = group }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.accent)
            }
        }
        .padding(14)
        .vaultCard()
    }

    private func tile(_ item: MediaItem, isKept: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            MediaThumbnail(item: item)
                .frame(width: 104, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isKept ? VaultPalette.success : palette.hairline, lineWidth: isKept ? 2.5 : 1)
                )
                .overlay(alignment: .topLeading) {
                    if isKept {
                        Text(L10n.Duplicates.keep)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(VaultPalette.success, in: Capsule())
                            .padding(6)
                    }
                }
            Text(item.width > 0 ? "\(item.width)×\(item.height)" : item.name)
                .font(.mono(11))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .frame(width: 104, alignment: .leading)
            Text(Formatters.bytes(item.byteSize))
                .font(.mono(11))
                .foregroundStyle(palette.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isKept ? .isSelected : [])
    }

    private func rescan(_ scanner: DuplicateScanner) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await scanner.scan() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel(L10n.Duplicates.scan)
        }
    }
}
