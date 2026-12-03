import Foundation

/// Which of the user's server lists contained a merge request. One MR can be in several lists;
/// those entries are merged into ONE `MergeRequest` with the union of roles.
public struct MergeRequestRoles: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// From `authoredMergeRequests`.
    public static let author = MergeRequestRoles(rawValue: 1 << 0)
    /// From `assignedMergeRequests`.
    public static let assignee = MergeRequestRoles(rawValue: 1 << 1)
    /// From `reviewRequestedMergeRequests`.
    public static let reviewer = MergeRequestRoles(rawValue: 1 << 2)
    /// Author or assignee.
    public static let mine: MergeRequestRoles = [.author, .assignee]

    /// The user is author or assignee.
    public var isMine: Bool { !isDisjoint(with: .mine) }
    /// The user is a requested reviewer.
    public var isReviewer: Bool { contains(.reviewer) }
}

/// Stable identity of a merge request across instances.
public struct MergeRequestKey: Hashable, Codable, Sendable, CustomStringConvertible {
    public var instanceID: UUID
    /// GraphQL global id of the merge request.
    public var mergeRequestID: String

    public init(instanceID: UUID, mergeRequestID: String) {
        self.instanceID = instanceID
        self.mergeRequestID = mergeRequestID
    }

    public var description: String { "\(instanceID.uuidString)|\(mergeRequestID)" }
}

/// The project a merge request belongs to.
public struct ProjectRef: Codable, Hashable, Sendable {
    /// Short name ("api-gateway").
    public var name: String
    /// Full path ("platform/api-gateway").
    public var fullPath: String
    /// Human path ("Platform / API Gateway").
    public var nameWithNamespace: String
    public var webURL: URL?

    public init(name: String, fullPath: String, nameWithNamespace: String, webURL: URL? = nil) {
        self.name = name
        self.fullPath = fullPath
        self.nameWithNamespace = nameWithNamespace
        self.webURL = webURL
    }
}

/// A merge request label.
public struct MergeRequestLabel: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    /// Hex colour as delivered, e.g. `#1f75cb`.
    public var color: String
    public var id: String { title }

    public init(title: String, color: String) {
        self.title = title
        self.color = color
    }
}

/// A requested reviewer and their interaction state.
public struct Reviewer: Codable, Hashable, Sendable, Identifiable {
    public var user: GitLabUser
    /// nil when the server doesn't expose `mergeRequestInteraction`.
    public var reviewState: ReviewState?
    /// Whether this reviewer currently approves the MR.
    public var approved: Bool

    public var id: String { user.id }

    public init(user: GitLabUser, reviewState: ReviewState? = nil, approved: Bool = false) {
        self.user = user
        self.reviewState = reviewState
        self.approved = approved
    }
}

/// Approval information prepared for display. Covers EE (rules: "1/2") and CE (approved-by list only).
public struct ApprovalSummary: Hashable, Sendable {
    /// Users who approved.
    public var approvedBy: [GitLabUser]
    /// EE only: approvals required by rules. nil on CE or when the field is unavailable.
    public var required: Int?
    /// EE only: approvals still missing.
    public var left: Int?
    /// GitLab's own `approved` flag.
    public var isApproved: Bool

    public init(approvedBy: [GitLabUser], required: Int?, left: Int?, isApproved: Bool) {
        self.approvedBy = approvedBy
        self.required = required
        self.left = left
        self.isApproved = isApproved
    }

    /// True when approval rules are known (EE-style display).
    public var hasRules: Bool { (required ?? 0) > 0 }

    /// Number of approvals given (rules-based when available).
    public var givenCount: Int {
        if let required, let left, required > 0 { return max(0, required - left) }
        return approvedBy.count
    }

    /// Nothing to show: no rules and nobody approved.
    public var isEmpty: Bool { !hasRules && approvedBy.isEmpty }

    /// All required approvals are present (EE) or at least one approval exists (CE).
    public var isSatisfied: Bool {
        if hasRules { return (left ?? 1) <= 0 }
        return !approvedBy.isEmpty
    }

    /// Compact text: "1/2" (EE) or "2" (CE count), "" when empty.
    public var compactText: String {
        if let required, required > 0 { return "\(givenCount)/\(required)" }
        return approvedBy.isEmpty ? "" : "\(approvedBy.count)"
    }

    /// Accessible/tooltip text, e.g. "1 of 2 approvals" or "Approved by Alex Kim and Mia Chen".
    public var description: String {
        if let required, required > 0 {
            let base = "\(givenCount) of \(required) approval\(required == 1 ? "" : "s")"
            return approvedBy.isEmpty ? base : base + " (" + Self.names(approvedBy) + ")"
        }
        if approvedBy.isEmpty { return "No approvals yet" }
        return "Approved by " + Self.names(approvedBy)
    }

    private static func names(_ users: [GitLabUser]) -> String {
        let names = users.map(\.displayName)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return names[0] + " and " + names[1]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }
}

/// An open merge request as seen by the current user on one instance.
public struct MergeRequest: Identifiable, Codable, Hashable, Sendable {
    /// GraphQL global id (`gid://gitlab/MergeRequest/123`). Unique per instance only; use `key` across instances.
    public var id: String
    public var instanceID: UUID
    public var iid: Int
    /// Short reference as delivered ("!123").
    public var reference: String
    public var title: String
    /// The MR page as delivered (untrusted). Open or copy it only via `MergeRequestItem.webURL`
    /// (checked by `LinkPolicy`).
    public var webURL: URL
    public var draft: Bool
    public var state: MergeRequestState
    public var createdAt: Date
    public var updatedAt: Date
    public var sourceBranch: String
    public var targetBranch: String
    public var project: ProjectRef
    public var author: GitLabUser
    public var assignees: [GitLabUser]
    public var reviewers: [Reviewer]
    public var approvedBy: [GitLabUser]
    public var approved: Bool
    /// EE only; nil when the server lacks the field.
    public var approvalsRequired: Int?
    /// EE only; nil when the server lacks the field.
    public var approvalsLeft: Int?
    public var conflicts: Bool
    public var shouldBeRebased: Bool
    public var mergeStatus: DetailedMergeStatus
    public var pipeline: Pipeline?
    public var userNotesCount: Int
    public var resolvableThreads: Int
    public var resolvedThreads: Int
    public var autoMergeEnabled: Bool
    public var labels: [MergeRequestLabel]
    /// The user's relation(s) to this MR (union over the three server lists).
    public var roles: MergeRequestRoles

    public init(
        id: String,
        instanceID: UUID,
        iid: Int,
        reference: String? = nil,
        title: String,
        webURL: URL,
        draft: Bool = false,
        state: MergeRequestState = .opened,
        createdAt: Date,
        updatedAt: Date,
        sourceBranch: String,
        targetBranch: String = "main",
        project: ProjectRef,
        author: GitLabUser,
        assignees: [GitLabUser] = [],
        reviewers: [Reviewer] = [],
        approvedBy: [GitLabUser] = [],
        approved: Bool = false,
        approvalsRequired: Int? = nil,
        approvalsLeft: Int? = nil,
        conflicts: Bool = false,
        shouldBeRebased: Bool = false,
        mergeStatus: DetailedMergeStatus = .unchecked,
        pipeline: Pipeline? = nil,
        userNotesCount: Int = 0,
        resolvableThreads: Int = 0,
        resolvedThreads: Int = 0,
        autoMergeEnabled: Bool = false,
        labels: [MergeRequestLabel] = [],
        roles: MergeRequestRoles
    ) {
        self.id = id
        self.instanceID = instanceID
        self.iid = iid
        self.reference = reference ?? "!\(iid)"
        self.title = title
        self.webURL = webURL
        self.draft = draft
        self.state = state
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceBranch = sourceBranch
        self.targetBranch = targetBranch
        self.project = project
        self.author = author
        self.assignees = assignees
        self.reviewers = reviewers
        self.approvedBy = approvedBy
        self.approved = approved
        self.approvalsRequired = approvalsRequired
        self.approvalsLeft = approvalsLeft
        self.conflicts = conflicts
        self.shouldBeRebased = shouldBeRebased
        self.mergeStatus = mergeStatus
        self.pipeline = pipeline
        self.userNotesCount = userNotesCount
        self.resolvableThreads = resolvableThreads
        self.resolvedThreads = resolvedThreads
        self.autoMergeEnabled = autoMergeEnabled
        self.labels = labels
        self.roles = roles
    }

    /// Identity across instances.
    public var key: MergeRequestKey { MergeRequestKey(instanceID: instanceID, mergeRequestID: id) }

    /// `resolvableThreads - resolvedThreads`, never negative.
    public var unresolvedThreads: Int { max(0, resolvableThreads - resolvedThreads) }

    /// Project-qualified reference ("platform/api-gateway!123"), for copying.
    public var fullReference: String {
        let short = reference.hasPrefix("!") ? reference : "!\(iid)"
        return project.fullPath + short
    }

    /// Approval display data.
    public var approvals: ApprovalSummary {
        ApprovalSummary(approvedBy: approvedBy, required: approvalsRequired, left: approvalsLeft, isApproved: approved)
    }

    /// The reviewer entry of `user`, if the user is a requested reviewer.
    public func reviewer(matching user: GitLabUser) -> Reviewer? {
        reviewers.first { $0.user.isSameUser(as: user) }
    }

    /// True when has conflicts (flag or merge status).
    public var hasConflicts: Bool { conflicts || mergeStatus == .conflict }

    /// True when a rebase is needed (flag or merge status).
    public var needsRebase: Bool { shouldBeRebased || mergeStatus == .needRebase }

    /// Returns a copy whose roles are the union of both entries. Use when the same MR shows up in
    /// several server lists; the newer entry (by `updatedAt`) wins for all other fields.
    public func merged(with other: MergeRequest) -> MergeRequest {
        var result = other.updatedAt > updatedAt ? other : self
        result.roles = roles.union(other.roles)
        return result
    }

    /// Collapses duplicates (same `key`) into one entry each, merging roles. Keeps first-seen order.
    public static func mergingDuplicates(_ mergeRequests: [MergeRequest]) -> [MergeRequest] {
        var order: [MergeRequestKey] = []
        var byKey: [MergeRequestKey: MergeRequest] = [:]
        for mr in mergeRequests {
            if let existing = byKey[mr.key] {
                byKey[mr.key] = existing.merged(with: mr)
            } else {
                order.append(mr.key)
                byKey[mr.key] = mr
            }
        }
        return order.compactMap { byKey[$0] }
    }
}
