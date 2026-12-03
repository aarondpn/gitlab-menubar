import Foundation

/// `MergeRequestReviewState` from GraphQL (`reviewers.nodes[].mergeRequestInteraction.reviewState`).
public enum ReviewState: TolerantStringEnum {
    case unreviewed
    case reviewed
    case requestedChanges
    case approved
    case unapproved
    case reviewStarted
    case unknown(String)

    /// All values this app knows about.
    public static let knownCases: [ReviewState] = [.unreviewed, .reviewed, .requestedChanges, .approved, .unapproved, .reviewStarted]

    public init(rawValue: String) {
        let upper = rawValue.uppercased()
        self = Self.knownCases.first { $0.rawValue == upper } ?? .unknown(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .unreviewed: "UNREVIEWED"
        case .reviewed: "REVIEWED"
        case .requestedChanges: "REQUESTED_CHANGES"
        case .approved: "APPROVED"
        case .unapproved: "UNAPPROVED"
        case .reviewStarted: "REVIEW_STARTED"
        case .unknown(let raw): raw
        }
    }

    /// Short user-facing label ("Approved", "Changes requested", ...).
    public var title: String {
        switch self {
        case .unreviewed: "Not reviewed yet"
        case .reviewed: "Reviewed"
        case .requestedChanges: "Changes requested"
        case .approved: "Approved"
        case .unapproved: "Approval revoked"
        case .reviewStarted: "Review in progress"
        case .unknown(let raw): raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// True while the reviewer still owes a review (UNREVIEWED, REVIEW_STARTED, UNAPPROVED).
    public var isPending: Bool {
        switch self {
        case .unreviewed, .reviewStarted, .unapproved: true
        default: false
        }
    }
}

/// `DetailedMergeStatus` from GraphQL (`detailedMergeStatus`).
public enum DetailedMergeStatus: TolerantStringEnum {
    case unchecked, checking, mergeable, commitsStatus, ciMustPass, ciStillRunning
    case discussionsNotResolved, draftStatus, notOpen, notApproved, blockedStatus
    case externalStatusChecks, preparing, jiraAssociation, conflict, needRebase
    case approvalsSyncing, lockedPaths, lockedLFSFiles, mergeTime
    case securityPoliciesViolations, titleNotMatching, requestedChanges, securityPolicyPipelineCheck
    case unknown(String)

    /// All values this app knows about.
    public static let knownCases: [DetailedMergeStatus] = [
        .unchecked, .checking, .mergeable, .commitsStatus, .ciMustPass, .ciStillRunning,
        .discussionsNotResolved, .draftStatus, .notOpen, .notApproved, .blockedStatus,
        .externalStatusChecks, .preparing, .jiraAssociation, .conflict, .needRebase,
        .approvalsSyncing, .lockedPaths, .lockedLFSFiles, .mergeTime,
        .securityPoliciesViolations, .titleNotMatching, .requestedChanges, .securityPolicyPipelineCheck,
    ]

    public init(rawValue: String) {
        let upper = rawValue.uppercased()
        self = Self.knownCases.first { $0.rawValue == upper } ?? .unknown(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .unchecked: "UNCHECKED"
        case .checking: "CHECKING"
        case .mergeable: "MERGEABLE"
        case .commitsStatus: "COMMITS_STATUS"
        case .ciMustPass: "CI_MUST_PASS"
        case .ciStillRunning: "CI_STILL_RUNNING"
        case .discussionsNotResolved: "DISCUSSIONS_NOT_RESOLVED"
        case .draftStatus: "DRAFT_STATUS"
        case .notOpen: "NOT_OPEN"
        case .notApproved: "NOT_APPROVED"
        case .blockedStatus: "BLOCKED_STATUS"
        case .externalStatusChecks: "EXTERNAL_STATUS_CHECKS"
        case .preparing: "PREPARING"
        case .jiraAssociation: "JIRA_ASSOCIATION"
        case .conflict: "CONFLICT"
        case .needRebase: "NEED_REBASE"
        case .approvalsSyncing: "APPROVALS_SYNCING"
        case .lockedPaths: "LOCKED_PATHS"
        case .lockedLFSFiles: "LOCKED_LFS_FILES"
        case .mergeTime: "MERGE_TIME"
        case .securityPoliciesViolations: "SECURITY_POLICIES_VIOLATIONS"
        case .titleNotMatching: "TITLE_NOT_MATCHING"
        case .requestedChanges: "REQUESTED_CHANGES"
        case .securityPolicyPipelineCheck: "SECURITY_POLICY_PIPELINE_CHECK"
        case .unknown(let raw): raw
        }
    }

    /// User-facing explanation, e.g. for a tooltip ("Pipeline must succeed").
    public var title: String {
        switch self {
        case .unchecked: "Not checked yet"
        case .checking: "Checking mergeability"
        case .mergeable: "Ready to merge"
        case .commitsStatus: "Source branch has no commits"
        case .ciMustPass: "Pipeline must succeed"
        case .ciStillRunning: "Pipeline still running"
        case .discussionsNotResolved: "Unresolved threads"
        case .draftStatus: "Draft"
        case .notOpen: "Not open"
        case .notApproved: "Approval required"
        case .blockedStatus: "Blocked by another merge request"
        case .externalStatusChecks: "External status checks pending"
        case .preparing: "Preparing"
        case .jiraAssociation: "Jira issue required"
        case .conflict: "Merge conflicts"
        case .needRebase: "Needs rebase"
        case .approvalsSyncing: "Syncing approvals"
        case .lockedPaths: "Locked paths"
        case .lockedLFSFiles: "Locked LFS files"
        case .mergeTime: "Not allowed to merge yet"
        case .securityPoliciesViolations: "Security policy violations"
        case .titleNotMatching: "Title doesn't match the required pattern"
        case .requestedChanges: "Changes requested"
        case .securityPolicyPipelineCheck: "Security policy pipeline must succeed"
        case .unknown(let raw): raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// GitLab is still computing the status.
    public var isTransient: Bool {
        switch self {
        case .unchecked, .checking, .preparing, .approvalsSyncing: true
        default: false
        }
    }

    /// Merging is blocked by a rule outside the author's immediate control.
    public var isBlockedByRule: Bool {
        switch self {
        case .blockedStatus, .externalStatusChecks, .jiraAssociation, .lockedPaths, .lockedLFSFiles,
             .mergeTime, .securityPoliciesViolations, .securityPolicyPipelineCheck, .titleNotMatching,
             .commitsStatus, .ciMustPass:
            true
        default:
            false
        }
    }
}

/// Merge request state. The app normally only sees `opened` MRs; the others appear in events.
public enum MergeRequestState: TolerantStringEnum {
    case opened, closed, locked, merged
    case unknown(String)

    public static let knownCases: [MergeRequestState] = [.opened, .closed, .locked, .merged]

    public init(rawValue: String) {
        let lower = rawValue.lowercased()
        self = Self.knownCases.first { $0.rawValue == lower } ?? .unknown(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .opened: "opened"
        case .closed: "closed"
        case .locked: "locked"
        case .merged: "merged"
        case .unknown(let raw): raw
        }
    }
}
