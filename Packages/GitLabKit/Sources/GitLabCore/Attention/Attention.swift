import Foundation

/// The three popover sections. Every MR lands in exactly one.
public enum AttentionSection: String, CaseIterable, Codable, Hashable, Sendable, Identifiable, Comparable {
    /// The ball is in my court.
    case needsAttention
    /// Mine, but others have to act; or I already reviewed.
    case waitingOnOthers
    /// My own draft MRs.
    case drafts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .needsAttention: "Needs attention"
        case .waitingOnOthers: "Waiting on others"
        case .drafts: "Drafts"
        }
    }

    /// Suggested SF Symbol for the section header.
    public var symbolName: String {
        switch self {
        case .needsAttention: "exclamationmark.circle"
        case .waitingOnOthers: "hourglass"
        case .drafts: "pencil.circle"
        }
    }

    /// Display order.
    public var order: Int {
        switch self {
        case .needsAttention: 0
        case .waitingOnOthers: 1
        case .drafts: 2
        }
    }

    public static func < (lhs: AttentionSection, rhs: AttentionSection) -> Bool { lhs.order < rhs.order }
}

/// Semantic tone of a reason chip; the UI maps tones to colours.
public enum ReasonTone: String, Hashable, Sendable {
    /// Red: failed pipeline, conflicts.
    case critical
    /// Orange: rebase, threads, changes requested, no reviewer.
    case warning
    /// Accent: my review is requested.
    case action
    /// Green: ready to merge, approved.
    case success
    /// Blue/secondary: something is running or being checked.
    case progress
    /// Secondary: plain waiting / draft.
    case neutral
}

/// Why an MR is in its section. The first reason of an `Attention` is the primary chip.
public enum AttentionReason: Hashable, Sendable {
    // Needs attention — reviewer
    case reviewRequested
    case reviewInProgress
    // Needs attention — mine
    case pipelineFailed
    case conflicts
    case needsRebase
    case unresolvedThreads(Int)
    case changesRequested
    case readyToMerge
    case noReviewer
    // Waiting on others — mine
    case waitingForReview
    case waitingForApproval
    case pipelineRunning
    case mergeBlocked
    case checkingMergeability
    case autoMergeEnabled
    // Waiting on others — I reviewed
    case youRequestedChanges
    case youReviewed
    case youApproved
    /// Fallback when nothing more specific applies.
    case waiting
    // Drafts
    case draft

    /// Sort key: lower is more severe. Section order is handled separately.
    public var rank: Int {
        switch self {
        case .reviewRequested: 0
        case .reviewInProgress: 1
        case .pipelineFailed: 2
        case .conflicts: 3
        case .needsRebase: 4
        case .unresolvedThreads: 5
        case .changesRequested: 6
        case .readyToMerge: 7
        case .noReviewer: 8
        case .waitingForReview: 20
        case .waitingForApproval: 21
        case .pipelineRunning: 22
        case .mergeBlocked: 23
        case .checkingMergeability: 24
        case .autoMergeEnabled: 25
        case .youRequestedChanges: 26
        case .youReviewed: 27
        case .youApproved: 28
        case .waiting: 29
        case .draft: 40
        }
    }

    /// Chip text, e.g. "Review requested", "3 unresolved threads".
    public var title: String {
        switch self {
        case .reviewRequested: "Review requested"
        case .reviewInProgress: "Review in progress"
        case .pipelineFailed: "Pipeline failed"
        case .conflicts: "Conflicts"
        case .needsRebase: "Needs rebase"
        case .unresolvedThreads(let count): count == 1 ? "1 unresolved thread" : "\(count) unresolved threads"
        case .changesRequested: "Changes requested"
        case .readyToMerge: "Ready to merge"
        case .noReviewer: "No reviewer"
        case .waitingForReview: "Waiting for review"
        case .waitingForApproval: "Waiting for approval"
        case .pipelineRunning: "Pipeline running"
        case .mergeBlocked: "Merge blocked"
        case .checkingMergeability: "Checking mergeability"
        case .autoMergeEnabled: "Auto-merge enabled"
        case .youRequestedChanges: "You requested changes"
        case .youReviewed: "Reviewed"
        case .youApproved: "You approved"
        case .waiting: "Waiting on others"
        case .draft: "Draft"
        }
    }

    /// Semantic tone for colouring.
    public var tone: ReasonTone {
        switch self {
        case .pipelineFailed, .conflicts: .critical
        case .needsRebase, .unresolvedThreads, .changesRequested, .noReviewer: .warning
        case .reviewRequested, .reviewInProgress: .action
        case .readyToMerge, .youApproved: .success
        case .pipelineRunning, .checkingMergeability, .autoMergeEnabled: .progress
        case .waitingForReview, .waitingForApproval, .mergeBlocked, .youRequestedChanges, .youReviewed, .waiting, .draft: .neutral
        }
    }

    /// Suggested SF Symbol.
    public var symbolName: String {
        switch self {
        case .reviewRequested: "eye"
        case .reviewInProgress: "eye.fill"
        case .pipelineFailed: "xmark.circle.fill"
        case .conflicts: "exclamationmark.triangle.fill"
        case .needsRebase: "arrow.triangle.branch"
        case .unresolvedThreads: "bubble.left.and.bubble.right"
        case .changesRequested: "arrow.uturn.backward.circle"
        case .readyToMerge: "checkmark.circle.fill"
        case .noReviewer: "person.crop.circle.badge.questionmark"
        case .waitingForReview: "hourglass"
        case .waitingForApproval: "person.badge.clock"
        case .pipelineRunning: "circle.dotted.circle"
        case .mergeBlocked: "lock"
        case .checkingMergeability: "ellipsis.circle"
        case .autoMergeEnabled: "bolt.circle"
        case .youRequestedChanges: "arrow.uturn.backward"
        case .youReviewed: "checkmark.bubble"
        case .youApproved: "hand.thumbsup"
        case .waiting: "clock"
        case .draft: "pencil.circle"
        }
    }

    /// The reason is "my review is requested" (used by the review-requests-only badge).
    public var isReviewRequest: Bool { self == .reviewRequested || self == .reviewInProgress }

    /// The reason puts the MR into "Needs attention".
    public var isAttention: Bool { rank < 20 }
}

/// Classification of one MR: its section and ordered reasons (first = primary chip). Never empty.
public struct Attention: Hashable, Sendable {
    public var section: AttentionSection
    public var reasons: [AttentionReason]

    public init(section: AttentionSection, reasons: [AttentionReason]) {
        self.section = section
        self.reasons = reasons.isEmpty ? [.waiting] : reasons
    }

    /// The primary reason (chip).
    public var primaryReason: AttentionReason { reasons.first ?? .waiting }

    /// Reasons after the primary one.
    public var secondaryReasons: [AttentionReason] { Array(reasons.dropFirst()) }
}

/// Pure attention rules (see SPEC "Attention model").
///
/// Rules, evaluated per MR for the current user:
/// - Reviewer: reviewState UNREVIEWED / UNAPPROVED -> "Review requested", REVIEW_STARTED -> "Review in progress"
///   (needs attention). REVIEWED / APPROVED / REQUESTED_CHANGES -> "Reviewed" / "You approved" /
///   "You requested changes" (waiting). Unknown or missing state: approved flag -> "You approved",
///   otherwise "Review requested" (surfacing beats hiding). If the user is in the reviewer role but
///   not in the reviewer list, "Review requested".
/// - Mine (author or assignee), not draft: pipeline failed, conflicts, needs rebase, unresolved threads,
///   a reviewer requested changes, MERGEABLE ("Ready to merge"), no reviewers -> needs attention.
///   Otherwise waiting with: waiting for review, waiting for approval, pipeline running, merge blocked,
///   checking mergeability, auto-merge enabled (fallback "Waiting on others").
/// - Mine and draft: section Drafts (unless a reviewer reason needs attention), reasons = problems,
///   pipeline running, then "Draft".
/// - Several roles merge: any attention reason wins the section; reasons are sorted by `rank`.
public enum AttentionClassifier {
    /// Classifies `mr` from the perspective of `currentUser` (the token owner).
    public static func classify(_ mr: MergeRequest, currentUser: GitLabUser?) -> Attention {
        var attention: [AttentionReason] = []
        var waiting: [AttentionReason] = []

        if let reason = reviewerReason(for: mr, currentUser: currentUser) {
            if reason.isAttention { attention.append(reason) } else { waiting.append(reason) }
        }

        guard mr.roles.isMine else {
            if !attention.isEmpty { return Attention(section: .needsAttention, reasons: sortedReasons(attention)) }
            return Attention(section: .waitingOnOthers, reasons: sortedReasons(waiting))
        }

        let problems = ownProblems(mr, currentUser: currentUser)

        if mr.draft {
            var reasons = problems
            if mr.pipeline?.status.family.isInProgress == true { reasons.append(.pipelineRunning) }
            reasons.append(.draft)
            if !attention.isEmpty {
                return Attention(section: .needsAttention, reasons: sortedReasons(attention) + reasons)
            }
            return Attention(section: .drafts, reasons: sortedReasons(reasons))
        }

        attention += problems
        if mr.mergeStatus == .mergeable { attention.append(.readyToMerge) }
        if mr.reviewers.isEmpty { attention.append(.noReviewer) }
        if !attention.isEmpty {
            return Attention(section: .needsAttention, reasons: sortedReasons(attention))
        }
        return Attention(section: .waitingOnOthers, reasons: sortedReasons(ownWaiting(mr, currentUser: currentUser) + waiting))
    }

    /// Sorts items for display: section order, then primary reason rank, then `updatedAt` descending.
    public static func sorted(_ items: [MergeRequestItem]) -> [MergeRequestItem] {
        items.sorted { lhs, rhs in
            if lhs.attention.section != rhs.attention.section { return lhs.attention.section < rhs.attention.section }
            let l = lhs.attention.primaryReason.rank, r = rhs.attention.primaryReason.rank
            if l != r { return l < r }
            if lhs.mergeRequest.updatedAt != rhs.mergeRequest.updatedAt { return lhs.mergeRequest.updatedAt > rhs.mergeRequest.updatedAt }
            return lhs.id.description < rhs.id.description
        }
    }

    /// Where my review of `mr` stands, as one reason: `.reviewRequested` / `.reviewInProgress` (my
    /// review is owed) or `.youReviewed` / `.youApproved` / `.youRequestedChanges` (done). Nil when
    /// I'm not a requested reviewer. The one shared implementation of the reviewer rules (the
    /// notification differ uses it too).
    public static func reviewerReason(for mr: MergeRequest, currentUser: GitLabUser?) -> AttentionReason? {
        guard mr.roles.isReviewer else { return nil }
        return reviewerReason(currentUser.flatMap { mr.reviewer(matching: $0) })
    }

    // MARK: Rules

    static func reviewerReason(_ review: Reviewer?) -> AttentionReason {
        guard let review else { return .reviewRequested }
        switch review.reviewState {
        case .unreviewed?:
            return review.approved ? .youApproved : .reviewRequested
        case .unapproved?:
            return .reviewRequested
        case .reviewStarted?:
            return .reviewInProgress
        case .reviewed?:
            return .youReviewed
        case .approved?:
            return .youApproved
        case .requestedChanges?:
            return .youRequestedChanges
        case .unknown?, nil:
            return review.approved ? .youApproved : .reviewRequested
        }
    }

    static func ownProblems(_ mr: MergeRequest, currentUser: GitLabUser?) -> [AttentionReason] {
        var reasons: [AttentionReason] = []
        if mr.pipeline?.status.family == .failed { reasons.append(.pipelineFailed) }
        if mr.hasConflicts { reasons.append(.conflicts) }
        if mr.needsRebase { reasons.append(.needsRebase) }
        if mr.unresolvedThreads > 0 { reasons.append(.unresolvedThreads(mr.unresolvedThreads)) }
        let othersRequestedChanges = mr.reviewers.contains { reviewer in
            reviewer.reviewState == .requestedChanges && !(currentUser.map { reviewer.user.isSameUser(as: $0) } ?? false)
        }
        if othersRequestedChanges || mr.mergeStatus == .requestedChanges { reasons.append(.changesRequested) }
        return reasons
    }

    static func ownWaiting(_ mr: MergeRequest, currentUser: GitLabUser?) -> [AttentionReason] {
        var reasons: [AttentionReason] = []
        let others = mr.reviewers.filter { reviewer in !(currentUser.map { reviewer.user.isSameUser(as: $0) } ?? false) }
        let pendingReview = others.contains { reviewer in
            switch reviewer.reviewState {
            case .unreviewed?, .reviewStarted?, .unapproved?: !reviewer.approved || reviewer.reviewState == .unapproved
            case nil, .unknown?: !reviewer.approved
            default: false
            }
        }
        if pendingReview { reasons.append(.waitingForReview) }
        if mr.mergeStatus == .notApproved || (mr.approvalsLeft ?? 0) > 0 { reasons.append(.waitingForApproval) }
        if mr.pipeline?.status.family.isInProgress == true || mr.mergeStatus == .ciStillRunning { reasons.append(.pipelineRunning) }
        if mr.mergeStatus.isBlockedByRule { reasons.append(.mergeBlocked) }
        if mr.mergeStatus.isTransient { reasons.append(.checkingMergeability) }
        if mr.autoMergeEnabled { reasons.append(.autoMergeEnabled) }
        return reasons
    }

    static func sortedReasons(_ reasons: [AttentionReason]) -> [AttentionReason] {
        var seen = Set<AttentionReason>()
        let unique = reasons.filter { seen.insert($0).inserted }
        return unique.enumerated().sorted { a, b in
            a.element.rank != b.element.rank ? a.element.rank < b.element.rank : a.offset < b.offset
        }.map(\.element)
    }
}
