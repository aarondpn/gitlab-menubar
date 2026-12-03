import SwiftUI

/// Shown above the list when "Needs attention" is empty: the inbox is cleared.
struct AllCaughtUpCard: View {
    let waitingCount: Int
    @State private var didAppear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        HStack(spacing: Space.l) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Tone.success.foreground)
                .symbolEffect(.bounce, value: didAppear)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("You're all caught up")
                    .font(Typo.bodyEmphasized)
                Text(subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.ml)
        .background(CardBackground(tone: .success))
        .padding(.top, Space.s)
        .accessibilityElement(children: .combine)
        .onAppear {
            guard !reduceMotion, !isSnapshot else { return }
            didAppear = true
        }
    }

    private var subtitle: String {
        switch waitingCount {
        case 0: "Nothing needs your attention right now."
        case 1: "Nothing needs you. 1 merge request is with others."
        default: "Nothing needs you. \(waitingCount) merge requests are with others."
        }
    }
}
