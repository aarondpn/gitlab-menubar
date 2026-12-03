import GitLabCore
import SwiftUI

/// Collapsible section title with its count.
struct SectionHeader: View {
    let section: MergeRequestSection
    let onToggle: () -> Void
    @State private var isHovered = false

    var body: some View {
        let kind = section.section
        Button(action: onToggle) {
            HStack(spacing: Space.s) {
                Image(systemName: kind.headerSymbol)
                    .font(Typo.sectionTitle)
                    .foregroundStyle(kind.tone.foreground)
                    .frame(width: 14)
                Text(section.title)
                    .font(Typo.sectionTitle)
                    .foregroundStyle(kind == .needsAttention ? .primary : .secondary)
                CountBadge(count: section.count, tone: kind.tone)
                Spacer(minLength: Space.m)
                Image(systemName: "chevron.down")
                    .font(Typo.caption.weight(.bold))
                    .foregroundStyle(isHovered ? .secondary : .tertiary)
                    .rotationEffect(.degrees(section.isCollapsed ? -90 : 0))
            }
            .padding(.horizontal, Metrics.rowPaddingH)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xs + 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(section.isCollapsed ? "Show \(section.title)" : "Hide \(section.title)")
        .accessibilityLabel("\(section.title), \(section.count) merge request\(section.count == 1 ? "" : "s")")
        .accessibilityValue(section.isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isHeader)
    }
}
