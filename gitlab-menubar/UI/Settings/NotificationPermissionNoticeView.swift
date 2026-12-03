import GitLabCore
import SwiftUI

/// Inline notice under the permission status in Settings › Notifications, shown when the last
/// permission request did not settle anything (macOS refused without asking, or no choice was
/// recorded; the row's own button asks again then). Same anatomy as `NoticeBanner`: tinted card, glyph, title, message, actions.
struct NotificationPermissionNoticeView: View {
    let notice: NotificationPermissionNotice
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.ml) {
            Image(systemName: symbolName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tone.foreground)
                .frame(width: 20)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                texts
                if notice.kind == .refusedWithoutAsking {
                    actions
                        .padding(.top, Space.xs)
                }
            }
        }
        .padding(Space.ml)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground(tone: tone))
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(notice.title)
                .font(Typo.bodyEmphasized)
                .help(systemMessageHelp)
            Text(notice.message)
                .font(Typo.meta)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let recovery = notice.recovery {
                Text(recovery)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        HStack(spacing: Space.m) {
            if let location = notice.location {
                locationLabel(location)
            }
            Spacer(minLength: Space.xs)
            Button("Open System Settings") { BrowserLink.openNotificationSettings() }
            Button("Try Again", action: onRetry)
        }
        .controlSize(.small)
    }

    private func locationLabel(_ location: String) -> some View {
        Label(location, systemImage: notice.isLocationLikelyCause ? "folder.badge.questionmark" : "folder")
            .font(Typo.meta)
            .foregroundStyle(notice.isLocationLikelyCause ? AnyShapeStyle(tone.foreground) : AnyShapeStyle(.tertiary))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(location)
    }

    private var systemMessageHelp: String {
        guard let message = notice.systemMessage else { return "" }
        return "macOS: \(message)"
    }

    private var tone: Tone {
        notice.kind == .refusedWithoutAsking ? .warning : .progress
    }

    private var symbolName: String {
        notice.kind == .refusedWithoutAsking ? "exclamationmark.triangle.fill" : "bell.badge"
    }
}
