import SwiftUI

/// First run: what the app does and one clear way to connect.
struct OnboardingView: View {
    let onConnect: () -> Void

    var body: some View {
        VStack(spacing: Space.xl) {
            AppGlyphTile(size: 52)
                .padding(.top, Space.s)
            VStack(spacing: Space.s) {
                Text("Your merge requests, at a glance")
                    .font(Typo.display)
                    .multilineTextAlignment(.center)
                Text("Connect a GitLab instance to see what needs your review, how your pipelines are doing and what's ready to merge.")
                    .font(Typo.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Space.l) {
                FeatureRow(symbol: "tray.full", title: "One inbox for what needs you",
                           detail: "Review requests, failed pipelines, conflicts and open threads come first.")
                FeatureRow(symbol: "checkmark.circle", title: "Status at a glance",
                           detail: "Pipeline, approvals and threads for every merge request.")
                FeatureRow(symbol: "bell.badge", title: "Notified when it matters",
                           detail: "Pick exactly which changes deserve a notification.")
            }
            .padding(Space.l + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardBackground())
            VStack(spacing: Space.ml) {
                Button(action: onConnect) {
                    Text("Connect GitLab…")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                Text("Needs a personal access token with the read_api scope. It's kept in your Keychain and only sent to your GitLab server.")
                    .font(Typo.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.top, Space.m)
        .padding(.bottom, Space.xxl)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.l) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Typo.bodyEmphasized)
                Text(detail)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
