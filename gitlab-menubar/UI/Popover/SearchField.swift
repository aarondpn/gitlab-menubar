import SwiftUI

/// Rounded search field with a clear button and a ⌘F hint.
struct SearchField: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let focused = isFocused.wrappedValue
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $text, prompt: Text("Search merge requests"))
                .textFieldStyle(.plain)
                .focused(isFocused)
                .accessibilityLabel("Search merge requests")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .help("Clear search (Esc)")
                .accessibilityLabel("Clear search")
            } else if !focused {
                Text("⌘F")
                    .font(Typo.caption.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .font(Typo.body)
        .padding(.horizontal, Space.m)
        .frame(minHeight: Metrics.controlHeight)
        .background(shape.fill(Color.primary.opacity(contrast == .increased ? 0.1 : 0.06)))
        .overlay(shape.strokeBorder(focused ? Color.accentColor.opacity(0.75) : Color.primary.opacity(contrast == .increased ? 0.35 : 0.07),
                                    lineWidth: focused ? 1.5 : 0.5))
        .help("Searches titles, projects, branches, authors, labels and references like !482")
    }
}
