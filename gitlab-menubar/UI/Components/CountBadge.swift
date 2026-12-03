import SwiftUI

/// Small rounded count ("7") next to section titles and filters.
struct CountBadge: View {
    let count: Int
    var tone: Tone = .neutral
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(count, format: .number)
            .font(Typo.badge)
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 15)
            .background(Capsule(style: .continuous).fill(tone.fill(contrast)))
            .contentTransition(.numericText(value: Double(count)))
            .accessibilityHidden(true)
    }
}
