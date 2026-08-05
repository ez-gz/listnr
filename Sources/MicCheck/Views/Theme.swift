import SwiftUI

/// Shared visual tokens so cards, rows, and controls stay consistent across screens
/// instead of each view picking its own corner radius and fill opacity.
enum Theme {
    static let cardCornerRadius: CGFloat = 16
    static let rowCornerRadius: CGFloat = 12
    static let controlCornerRadius: CGFloat = 10
}

extension View {
    func cardStyle(cornerRadius: CGFloat = Theme.cardCornerRadius, fillOpacity: Double = 0.4) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.quaternary.opacity(fillOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(.separator.opacity(0.5), lineWidth: 1)
                )
        )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}
