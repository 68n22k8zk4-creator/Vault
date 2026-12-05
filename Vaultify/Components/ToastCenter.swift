import SwiftUI
import Observation

/// Short, non-blocking feedback after an action ("Moved 3 files", errors).
@MainActor
@Observable
final class ToastCenter {
    struct Toast: Identifiable, Equatable {
        enum Style { case info, success, error }
        let id = UUID()
        let text: String
        let style: Style
    }

    private(set) var current: Toast?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func show(_ text: String, style: Toast.Style = .success) {
        current = Toast(text: text, style: style)
        switch style {
        case .success: Haptics.success()
        case .error: Haptics.error()
        case .info: break
        }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func error(_ error: Error) {
        show(error.localizedDescription, style: .error)
    }
}

struct ToastView: View {
    let toast: ToastCenter.Toast
    @Environment(\.vaultPalette) private var palette

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(toast.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(GlassBackground(shape: Capsule()))
        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .padding(.horizontal, 24)
    }

    private var symbol: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch toast.style {
        case .info: return palette.accentSoft
        case .success: return VaultPalette.success
        case .error: return VaultPalette.danger
        }
    }
}
