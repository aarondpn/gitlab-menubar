import GitLabCore
import SwiftUI

/// Segmented All / To review / Mine filter with counts.
struct RoleFilterControl: View {
    @Binding var selection: RoleFilter
    let counts: [RoleFilter: Int]
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(RoleFilter.allCases.enumerated()), id: \.element) { index, filter in
                segment(filter, number: index + 1)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .fill(Color.primary.opacity(contrast == .increased ? 0.12 : 0.06)))
    }

    private func segment(_ filter: RoleFilter, number: Int) -> some View {
        let isSelected = filter == selection
        let count = counts[filter] ?? 0
        let shape = RoundedRectangle(cornerRadius: Radius.control - 2, style: .continuous)
        return Button {
            withMotion(reduceMotion) { selection = filter }
        } label: {
            HStack(spacing: 5) {
                Text(filter.title)
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .secondary : .tertiary)
            }
            .font(Typo.segment)
            .foregroundStyle(isSelected ? .primary : .secondary)
            .frame(maxWidth: .infinity, minHeight: 22)
            .contentShape(Rectangle())
            .background {
                if isSelected {
                    shape.fill(Palette.segmentSelected)
                        .shadow(color: .black.opacity(0.12), radius: 0.5, y: 0.5)
                        .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.4 : 0.05), lineWidth: 0.5))
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: .command)
        .help(filter.title + " (⌘" + String(number) + ")")
        .accessibilityLabel(filter.title)
        .accessibilityValue("\(count) merge request\(count == 1 ? "" : "s")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
