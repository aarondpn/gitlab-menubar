import Foundation

/// A change worth a notification, detected by diffing two snapshots (diffing lives in GitLabServices).
/// Carries ready-to-use user-facing texts; build it with the static factory functions.
public struct MergeRequestEvent: Identifiable, Codable, Hashable, Sendable {
    /// Event types. Each has one toggle in Settings > Notifications.
    public enum Kind: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
        /// I was asked to review (also re-requested).
        case reviewRequested
        /// The pipeline of my MR failed.
        case pipelineFailed
        /// The pipeline of my MR passed after failing. Off by default.
        case pipelineFixed
        /// My MR was approved.
        case approved
        /// A reviewer requested changes on my MR.
        case changesRequested
        /// New unresolved threads on my MR.
        case newUnresolvedThreads
        /// My MR became ready to merge.
        case readyToMerge
        /// My MR got conflicts or needs a rebase.
        case conflicts
        /// My MR was merged or closed.
        case mergedOrClosed
        /// An MR was assigned to me.
        case assigned
        /// An instance token expires soon.
        case tokenExpiringSoon

        public var id: String { rawValue }

        /// Toggle label in Settings.
        public var settingsTitle: String {
            switch self {
            case .reviewRequested: "Review requested"
            case .pipelineFailed: "Pipeline failed"
            case .pipelineFixed: "Pipeline fixed"
            case .approved: "Merge request approved"
            case .changesRequested: "Changes requested"
            case .newUnresolvedThreads: "New unresolved threads"
            case .readyToMerge: "Ready to merge"
            case .conflicts: "Conflicts or rebase needed"
            case .mergedOrClosed: "Merged or closed"
            case .assigned: "Assigned to you"
            case .tokenExpiringSoon: "Token expires soon"
            }
        }

        /// One-line explanation under the toggle.
        public var settingsDescription: String {
            switch self {
            case .reviewRequested: "Someone asks you to review a merge request, or asks again."
            case .pipelineFailed: "A pipeline fails on one of your merge requests."
            case .pipelineFixed: "A failing pipeline on one of your merge requests passes again."
            case .approved: "One of your merge requests gets an approval."
            case .changesRequested: "A reviewer requests changes on one of your merge requests."
            case .newUnresolvedThreads: "New unresolved threads appear on one of your merge requests."
            case .readyToMerge: "One of your merge requests can be merged."
            case .conflicts: "One of your merge requests has conflicts or needs a rebase."
            case .mergedOrClosed: "One of your merge requests is merged or closed."
            case .assigned: "A merge request is assigned to you."
            case .tokenExpiringSoon: "An access token expires within a week."
            }
        }

        /// Default toggle state.
        public var isEnabledByDefault: Bool { self != .pipelineFixed }

        /// Suggested SF Symbol.
        public var symbolName: String {
            switch self {
            case .reviewRequested: "eye"
            case .pipelineFailed: "xmark.circle"
            case .pipelineFixed: "checkmark.circle"
            case .approved: "hand.thumbsup"
            case .changesRequested: "arrow.uturn.backward.circle"
            case .newUnresolvedThreads: "bubble.left.and.bubble.right"
            case .readyToMerge: "arrow.triangle.merge"
            case .conflicts: "exclamationmark.triangle"
            case .mergedOrClosed: "checkmark.seal"
            case .assigned: "person.crop.circle.badge.plus"
            case .tokenExpiringSoon: "key"
            }
        }
    }

    /// Stable identity: kind + instance + MR. Usable as notification identifier.
    public var id: String
    public var kind: Kind
    public var instanceID: UUID
    public var instanceName: String
    /// The MR the event refers to (nil for `.tokenExpiringSoon`).
    public var mergeRequest: MergeRequest?
    /// Notification title.
    public var title: String
    /// Notification subtitle (project + reference).
    public var subtitle: String
    /// Notification body.
    public var body: String
    /// What a click opens (the MR, or the token page).
    public var url: URL?
    public var occurredAt: Date

    public init(kind: Kind, instance: GitLabInstance, mergeRequest: MergeRequest?, title: String, subtitle: String, body: String, url: URL?, occurredAt: Date = .now) {
        self.id = [kind.rawValue, instance.id.uuidString, mergeRequest?.id ?? ""].joined(separator: "|")
        self.kind = kind
        self.instanceID = instance.id
        self.instanceName = instance.name
        self.mergeRequest = mergeRequest
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.url = url
        self.occurredAt = occurredAt
    }

    // MARK: Factories

    private static func make(_ kind: Kind, _ mr: MergeRequest, _ instance: GitLabInstance, title: String, body: String, at date: Date) -> MergeRequestEvent {
        MergeRequestEvent(kind: kind, instance: instance, mergeRequest: mr, title: title,
                          subtitle: "\(mr.project.name) \(mr.reference)", body: body, url: mr.webURL, occurredAt: date)
    }

    /// Review requested from me (`reRequested` when it was requested again).
    public static func reviewRequested(_ mr: MergeRequest, instance: GitLabInstance, reRequested: Bool = false, at date: Date = .now) -> MergeRequestEvent {
        make(.reviewRequested, mr, instance, title: reRequested ? "Review requested again" : "Review requested",
             body: "\(mr.author.displayName): \(mr.title)", at: date)
    }

    /// Pipeline failed on my MR.
    public static func pipelineFailed(_ mr: MergeRequest, instance: GitLabInstance, at date: Date = .now) -> MergeRequestEvent {
        var body = mr.title
        if let count = mr.pipeline?.failedJobsCount, count > 0 {
            body += " — \(count) failed job\(count == 1 ? "" : "s")"
        }
        return make(.pipelineFailed, mr, instance, title: "Pipeline failed", body: body, at: date)
    }

    /// Pipeline passed again on my MR.
    public static func pipelineFixed(_ mr: MergeRequest, instance: GitLabInstance, at date: Date = .now) -> MergeRequestEvent {
        make(.pipelineFixed, mr, instance, title: "Pipeline fixed", body: mr.title, at: date)
    }

    /// My MR was approved (`by` = new approvers, may be empty).
    public static func approved(_ mr: MergeRequest, instance: GitLabInstance, by approvers: [GitLabUser] = [], at date: Date = .now) -> MergeRequestEvent {
        let who = approvers.map(\.displayName).joined(separator: ", ")
        return make(.approved, mr, instance, title: "Merge request approved",
                    body: who.isEmpty ? mr.title : "\(who) approved: \(mr.title)", at: date)
    }

    /// Changes requested on my MR.
    public static func changesRequested(_ mr: MergeRequest, instance: GitLabInstance, by reviewer: GitLabUser? = nil, at date: Date = .now) -> MergeRequestEvent {
        make(.changesRequested, mr, instance, title: "Changes requested",
             body: reviewer.map { "\($0.displayName): \(mr.title)" } ?? mr.title, at: date)
    }

    /// New unresolved threads on my MR (`newThreads` = how many appeared).
    public static func newUnresolvedThreads(_ mr: MergeRequest, instance: GitLabInstance, newThreads: Int, at date: Date = .now) -> MergeRequestEvent {
        let count = max(1, newThreads)
        return make(.newUnresolvedThreads, mr, instance,
                    title: count == 1 ? "New unresolved thread" : "\(count) new unresolved threads", body: mr.title, at: date)
    }

    /// My MR became ready to merge.
    public static func readyToMerge(_ mr: MergeRequest, instance: GitLabInstance, at date: Date = .now) -> MergeRequestEvent {
        make(.readyToMerge, mr, instance, title: "Ready to merge", body: mr.title, at: date)
    }

    /// My MR got conflicts (or only needs a rebase when `rebaseOnly`).
    public static func conflicts(_ mr: MergeRequest, instance: GitLabInstance, rebaseOnly: Bool = false, at date: Date = .now) -> MergeRequestEvent {
        make(.conflicts, mr, instance, title: rebaseOnly ? "Needs rebase" : "Merge conflicts", body: mr.title, at: date)
    }

    /// My MR was merged (`merged == true`) or closed.
    public static func mergedOrClosed(_ mr: MergeRequest, instance: GitLabInstance, merged: Bool, at date: Date = .now) -> MergeRequestEvent {
        make(.mergedOrClosed, mr, instance, title: merged ? "Merged" : "Closed", body: mr.title, at: date)
    }

    /// An MR was assigned to me.
    public static func assigned(_ mr: MergeRequest, instance: GitLabInstance, at date: Date = .now) -> MergeRequestEvent {
        make(.assigned, mr, instance, title: "Assigned to you", body: "\(mr.author.displayName): \(mr.title)", at: date)
    }

    /// The instance's token expires soon. Clicking opens the "create token" page.
    public static func tokenExpiringSoon(instance: GitLabInstance, expiresAt: Date, now: Date = .now) -> MergeRequestEvent {
        let days = TokenExpiryInfo(expiresAt: expiresAt, checkedAt: now).daysRemaining(now: now) ?? 0
        let when = days <= 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
        return MergeRequestEvent(kind: .tokenExpiringSoon, instance: instance, mergeRequest: nil,
                                 title: "Access token expires \(when)", subtitle: instance.name,
                                 body: "Create a new token for \(instance.displayHost) and enter it in Settings.",
                                 url: instance.createTokenURL, occurredAt: now)
    }

    // MARK: Summary

    /// Above this many events from one refresh, post a single summary instead.
    public static let summaryThreshold = 4

    /// Text for a single summary notification.
    public struct Summary: Hashable, Sendable {
        public var title: String
        public var body: String
    }

    /// Builds the summary text for many events from one refresh.
    public static func summary(of events: [MergeRequestEvent]) -> Summary {
        let mrCount = Set(events.compactMap { $0.mergeRequest?.key }).count
        let title = mrCount > 0
            ? "\(events.count) updates on \(mrCount) merge request\(mrCount == 1 ? "" : "s")"
            : "\(events.count) updates"
        var counts: [Kind: Int] = [:]
        for event in events { counts[event.kind, default: 0] += 1 }
        let parts = Kind.allCases.compactMap { kind -> String? in
            guard let count = counts[kind] else { return nil }
            return count == 1 ? kind.settingsTitle : "\(kind.settingsTitle) ×\(count)"
        }
        return Summary(title: title, body: parts.joined(separator: " · "))
    }
}
