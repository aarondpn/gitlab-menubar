import GitLabCore
import SwiftUI

/// The primary reason a merge request is in front of you ("Review requested", "Pipeline failed").
struct ReasonChip: View {
    let reason: AttentionReason
    var otherReasons: [AttentionReason] = []
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let tone = reason.tone.tone
        let shape = RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
        HStack(spacing: 3) {
            Image(systemName: reason.symbolName)
                .imageScale(.small)
            Text(reason.title)
                .lineLimit(1)
        }
        .font(Typo.chip)
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.xxs)
        .background(shape.fill(tone.fill(contrast)))
        .overlay {
            if contrast == .increased { shape.strokeBorder(tone.foreground.opacity(0.7), lineWidth: 1) }
        }
        .fixedSize()
        .help(helpText)
    }

    private var helpText: String {
        guard !otherReasons.isEmpty else { return reason.title }
        return ([reason] + otherReasons).map(\.title).joined(separator: " · ")
    }
}
