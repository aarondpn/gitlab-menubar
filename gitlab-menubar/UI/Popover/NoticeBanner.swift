import GitLabCore
import SwiftUI

/// Calm, specific, actionable banner (unreachable, token problems, token expiry).
struct NoticeBanner: View {
    let notice: StatusNotice
    let showsInstanceName: Bool
    let perform: (RecoveryAction, UUID) -> Void
    @Environment(\.referenceDate) private var now

    var body: some View {
        HStack(alignment: .top, spacing: Space.ml) {
            Image(systemName: notice.symbolName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(notice.tone.foreground)
                .frame(width: 20)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsInstanceName ? notice.title + " · " + notice.instanceName : notice.title)
                        .font(Typo.bodyEmphasized)
                    Text(notice.message)
                        .font(Typo.meta)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                if notice.dataAsOf != nil || notice.action != .none {
                    HStack(spacing: Space.m) {
                        if let asOf = notice.dataAsOf {
                            Text("Last updated " + RelativeTime.phrase(asOf, now: now))
                                .font(Typo.meta)
                                .foregroundStyle(.tertiary)
                                .help(RelativeTime.absolute(asOf))
                        }
                        Spacer(minLength: Space.xs)
                        if notice.action != .none {
                            Button(notice.action.title) { perform(notice.action, notice.instanceID) }
                                .controlSize(.small)
                        }
                    }
                    .padding(.top, Space.xs)
                }
            }
        }
        .padding(Space.ml)
        .background(CardBackground(tone: notice.tone))
    }
}

/// Banners stacked under the filters.
struct NoticeStack: View {
    let notices: [StatusNotice]
    let showsInstanceName: Bool
    let perform: (RecoveryAction, UUID) -> Void

    var body: some View {
        VStack(spacing: Space.s) {
            ForEach(notices) { notice in
                NoticeBanner(notice: notice, showsInstanceName: showsInstanceName, perform: perform)
            }
        }
        .padding(.horizontal, Metrics.controlInset)
        .padding(.bottom, Space.ml)
    }
}
