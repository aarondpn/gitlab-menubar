import AppKit
import GitLabCore
import SwiftUI

/// One instance in Settings: who you are there, how it's doing, and its actions.
struct InstanceSettingsRow: View {
    let summary: InstanceSummary
    let onToggle: (Bool) -> Void
    let onEdit: () -> Void
    let onUpdateToken: () -> Void
    let onRemove: () -> Void
    @Environment(\.referenceDate) private var now

    var body: some View {
        let instance = summary.instance
        HStack(alignment: .center, spacing: Space.l) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(instance.name)
                    .font(Typo.bodyEmphasized)
                Text(subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                statusLine
                if let expiry = expiryLine {
                    HStack(spacing: 3) {
                        Image(systemName: "clock.badge.exclamationmark").imageScale(.small)
                        Text(expiry.text)
                    }
                    .font(Typo.meta)
                    .foregroundStyle(expiry.tone.foreground)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.m)
            if needsToken {
                Button("Update Token…", action: onUpdateToken)
            } else {
                Button("Edit…", action: onEdit)
            }
            Toggle("Enabled", isOn: Binding(get: { instance.isEnabled }, set: { onToggle($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .help(instance.isEnabled ? "Pause \(instance.name)" : "Resume \(instance.name)")
                .accessibilityLabel("Fetch merge requests from \(instance.name)")
            Menu {
                Button("Edit…", action: onEdit)
                Button("Update Token…", action: onUpdateToken)
                Button("Open in Browser") { BrowserLink.open(LinkPolicy.browserURL(instance.baseURL, for: instance)) }
                Divider()
                Button("Remove…", role: .destructive, action: onRemove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions for \(instance.name)")
            .accessibilityLabel("More actions for \(instance.name)")
        }
        .padding(.vertical, Space.xs)
        .opacity(instance.isEnabled ? 1 : 0.7)
    }

    private var avatar: some View {
        let user = summary.user ?? GitLabUser(id: "", username: summary.instance.name, name: summary.instance.name)
        return AvatarView(user: user, url: LinkPolicy.fetchURL(user.avatarURL, for: summary.instance), size: 34)
            .overlay(alignment: .bottomTrailing) {
                HealthIcon(health: summary.health)
                    .font(.system(size: 12, weight: .semibold))
                    .background(Circle().fill(.background).padding(-1.5))
                    .offset(x: 3, y: 3)
            }
    }

    private var subtitle: String {
        var parts = [summary.instance.displayHost]
        if let user = summary.user { parts.append(user.handle) }
        if let version = summary.gitLabVersion { parts.append("GitLab " + version) }
        return parts.joined(separator: " · ")
    }

    private var needsToken: Bool {
        summary.health == .authProblem
    }

    private var statusLine: some View {
        HStack(spacing: Space.xs) {
            Text(statusText)
        }
        .font(Typo.meta)
        .foregroundStyle(summary.health == .ok || summary.health == .disabled || summary.health == .loading
                         ? Palette.neutral : summary.health.tone.foreground)
    }

    private var statusText: String {
        let updated = summary.lastUpdatedAt.map { RelativeTime.phrase($0, now: now) }
        switch summary.health {
        case .ok:
            let open = summary.mergeRequestCount == 1 ? "1 open merge request" : "\(summary.mergeRequestCount) open merge requests"
            return "Connected · " + open + (updated.map { " · updated " + $0 } ?? "")
        case .loading:
            return "Connecting…"
        case .disabled:
            return "Paused — not fetching"
        case .stale:
            return "Data is out of date" + (updated.map { " · updated " + $0 } ?? "")
        case .offline:
            return (summary.status.error?.title ?? "Can't reach server") + (updated.map { " · data from " + $0 } ?? "")
        case .authProblem:
            if summary.tokenExpiryStatus == .expired { return "Token expired" }
            return summary.status.error?.title ?? "Token problem"
        case .error:
            return summary.status.error?.title ?? "Error"
        }
    }

    private var expiryLine: (text: String, tone: Tone)? {
        switch summary.tokenExpiryStatus {
        case .expiringSoon(let days):
            return (days == 1 ? "Token expires tomorrow" : "Token expires in \(days) days", .warning)
        case .expired where summary.health != .authProblem:
            return ("Token expired", .critical)
        default:
            return nil
        }
    }
}
