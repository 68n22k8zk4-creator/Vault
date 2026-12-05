import SwiftUI

struct DiagnosticsView: View {
    @Environment(\.vaultPalette) private var palette
    @Environment(\.services) private var services
    @State private var model = DiagnosticsModel()

    var body: some View {
        List {
            Section {
                Text(L10n.Diagnostics.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            Section(L10n.Diagnostics.sectionBuild) {
                infoRow(L10n.Diagnostics.version, value: Bundle.main.versionString)
                infoRow(L10n.Diagnostics.bundleID, value: Bundle.main.bundleIdentifier ?? "—")
                infoRow(L10n.Diagnostics.system, value: "iOS \(UIDevice.current.systemVersion)")
                infoRow(L10n.Diagnostics.freeSpace, value: DiskSpace.availableBytes().map(DiskSpace.format) ?? "—")
            }
            .listRowBackground(palette.surface)

            Section(L10n.Diagnostics.sectionChecks) {
                ForEach(DiagnosticsModel.Check.allCases) { check in
                    checkRow(check)
                }
            }
            .listRowBackground(palette.surface)

            Section {
                HStack(spacing: 12) {
                    Button {
                        Task { await model.runAll(services: services) }
                    } label: {
                        Label(L10n.Diagnostics.runChecks, systemImage: "checkmark.shield")
                    }
                    .buttonStyle(.vaultPrimary)
                    .disabled(model.isRunning)

                    Button {
                        Task { await model.runBiometrics() }
                    } label: {
                        Image(systemName: "faceid")
                            .font(.system(size: 22, weight: .medium))
                            .frame(width: 52, height: 52)
                            .foregroundStyle(palette.accentSoft)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Diagnostics.checkBiometrics)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(L10n.Diagnostics.footer)
                    .padding(.top, 12)
                    .padding(.bottom, TabBarMetrics.contentInset)
            }
        }
        .vaultListStyle(palette)
        .navigationTitle(L10n.Diagnostics.title)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: model.isRunning) { wasRunning, isRunning in
            wasRunning && !isRunning
        }
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(palette.textPrimary)
            Spacer(minLength: 12)
            Text(value)
                .font(.mono(14))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func checkRow(_ check: DiagnosticsModel.Check) -> some View {
        let status = model.status(of: check)
        return HStack(spacing: 12) {
            statusIcon(status).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title).foregroundStyle(palette.textPrimary)
                if let detail = Self.detail(of: status) {
                    Text(detail)
                        .font(.mono(12))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func statusIcon(_ status: DiagnosticsModel.Status) -> some View {
        switch status {
        case .pending:
            Image(systemName: "circle.dashed").foregroundStyle(palette.textSecondary)
        case .running:
            ProgressView().tint(palette.accentSoft)
        case .passed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(VaultPalette.success)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(VaultPalette.danger)
        }
    }

    private static func detail(of status: DiagnosticsModel.Status) -> String? {
        switch status {
        case .pending: return L10n.Common.pending
        case .running: return nil
        case .passed(let text): return "\(L10n.Common.ok) · \(text)"
        case .failed(let text): return "\(L10n.Common.failed) · \(text)"
        }
    }
}
