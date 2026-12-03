import GitLabCore
import SwiftUI

/// Connection status per instance (or a short confirmation like "Copied link"), and Quit.
struct PopoverFooter: View {
    let instances: [InstanceSummary]
    let message: String?
    let onQuit: () -> Void
    @Environment(\.referenceDate) private var now

    var body: some View {
        HStack(spacing: Space.m) {
            Group {
                if let message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Tone.success.foreground)
                        .lineLimit(1)
                        .transition(.opacity)
                } else {
                    HStack(spacing: Space.ml) {
                        ForEach(instances) { summary in
                            instanceStatus(summary)
                        }
                    }
                    .transition(.opacity)
                }
            }
            Spacer(minLength: Space.m)
            Button("Quit", action: onQuit)
                .buttonStyle(QuietButtonStyle())
                .keyboardShortcut("q", modifiers: .command)
                .help("Quit GitLab Menubar (⌘Q)")
        }
        .font(Typo.meta)
        .padding(.leading, Metrics.chromeInset)
        .padding(.trailing, Metrics.controlInset - 2)
        .padding(.vertical, Space.s)
    }

    private func instanceStatus(_ summary: InstanceSummary) -> some View {
        HStack(spacing: Space.xs) {
            HealthIcon(health: summary.health)
            Text(instances.count == 1 ? summary.instance.displayHost : summary.instance.name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .help(helpText(summary))
        .accessibilityElement(children: .combine)
    }

    private func helpText(_ summary: InstanceSummary) -> String {
        var text = summary.instance.name + " (" + summary.instance.displayHost + "): " + summary.health.title
        if let updated = summary.lastUpdatedAt { text += ", updated " + RelativeTime.phrase(updated, now: now) }
        return text
    }
}
