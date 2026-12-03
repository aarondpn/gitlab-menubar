import SwiftUI

/// Centered state view: a haloed symbol, a title, one or two sentences, optional actions.
struct EmptyStateView<Actions: View>: View {
    let symbol: String
    let tone: Tone
    let title: String
    let message: String
    /// Bounce the symbol once on appear (rewarding states).
    var celebrates = false
    @ViewBuilder var actions: Actions

    @State private var didAppear = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        VStack(spacing: Space.l) {
            ZStack {
                Circle()
                    .fill(tone.fill(contrast))
                    .frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(tone.foreground)
                    .symbolEffect(.bounce, value: didAppear)
            }
            .accessibilityHidden(true)
            VStack(spacing: Space.xs) {
                Text(title)
                    .font(Typo.display)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(Typo.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            actions
                .padding(.top, Space.xs)
        }
        .padding(.horizontal, Space.xxxl)
        .padding(.vertical, Space.xxxl)
        .frame(maxWidth: .infinity)
        .onAppear {
            guard celebrates, !reduceMotion, !isSnapshot else { return }
            didAppear = true
        }
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(symbol: String, tone: Tone, title: String, message: String, celebrates: Bool = false) {
        self.init(symbol: symbol, tone: tone, title: title, message: message, celebrates: celebrates) { EmptyView() }
    }
}
