import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// `.vlt`, declared in Info.plist.
    static let vaultifyBackup = UTType("com.vaultify.backup") ?? .data
}

/// Picks one or more `.vlt` parts in place (no copy: backups can be many gigabytes).
/// The returned URLs are security-scoped; callers start/stop access around reading.
struct BackupFilePicker: UIViewControllerRepresentable {
    let onFinish: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.vaultifyBackup], asCopy: false)
        controller.allowsMultipleSelection = true
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFinish: ([URL]) -> Void
        init(onFinish: @escaping ([URL]) -> Void) { self.onFinish = onFinish }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish([])
        }
    }
}

/// Picks the folder backups are written to (Files, iCloud Drive, a USB drive…).
struct BackupFolderPicker: UIViewControllerRepresentable {
    let onFinish: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        controller.allowsMultipleSelection = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onFinish: (URL?) -> Void
        init(onFinish: @escaping (URL?) -> Void) { self.onFinish = onFinish }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onFinish(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onFinish(nil)
        }
    }
}

/// Password input with a show/hide toggle (backup passwords are long; seeing them avoids typos).
struct BackupPasswordField: View {
    let title: String
    @Binding var text: String
    @State private var revealed = false
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "key")
                .foregroundStyle(palette.accentSoft)
                .frame(width: 22)
            Group {
                if revealed {
                    TextField(title, text: $text)
                } else {
                    SecureField(title, text: $text)
                }
            }
            .textContentType(.newPassword)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .foregroundStyle(palette.textPrimary)
            Button {
                revealed.toggle()
            } label: {
                Image(systemName: revealed ? "eye.slash" : "eye")
                    .foregroundStyle(palette.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(revealed ? L10n.Backup.hidePassword : L10n.Backup.showPassword)
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.hairline, lineWidth: 1))
    }
}

/// Phase title, bar, bytes and Cancel — shared by all backup sheets.
struct BackupProgressPanel: View {
    let job: BackupManager.Job
    let onCancel: () -> Void
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                ProgressRing(progress: job.fraction, lineWidth: 5)
                    .frame(width: 92, height: 92)
                Text(job.total > 0 ? "\(Int(job.fraction * 100))%" : "…")
                    .font(.mono(18))
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.numericText())
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
            if job.total > 0 {
                Text("\(Formatters.bytes(job.done)) / \(Formatters.bytes(job.total))")
                    .font(.mono(13))
                    .foregroundStyle(palette.textSecondary)
            }
            Text(L10n.Backup.keepOpen)
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            if job.phase != .applying {
                Button(L10n.Common.cancel, role: .cancel, action: onCancel)
                    .buttonStyle(.vaultSecondary)
            }
        }
        .padding(.vertical, 8)
    }

    private var title: String {
        switch job.phase {
        case .preparing: return L10n.Backup.phasePreparing
        case .writing: return L10n.Backup.phaseWriting
        case .verifying: return L10n.Backup.phaseVerifying
        case .unpacking: return L10n.Backup.phaseUnpacking
        case .applying: return L10n.Backup.phaseApplying
        }
    }
}
