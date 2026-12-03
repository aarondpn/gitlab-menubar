import Foundation
import GitLabCore

/// The three per-user merge request lists. Each is fetched with its own request: one list with
/// the full field set costs ~145 of GitLab's complexity limit of 250, two would exceed it.
enum MergeRequestList: String, CaseIterable, Hashable, Sendable {
    case authored = "authoredMergeRequests"
    case assigned = "assignedMergeRequests"
    case reviewRequested = "reviewRequestedMergeRequests"

    /// The role an MR gets from being in this list.
    var role: MergeRequestRoles {
        switch self {
        case .authored: .author
        case .assigned: .assignee
        case .reviewRequested: .reviewer
        }
    }
}

/// Fields that exist only on some GitLab editions/versions. When the server answers with an
/// `undefinedField` error naming one of them, the client drops it, retries and remembers that
/// for the instance (introspection can't be trusted for this; see SPEC "GitLab API facts").
enum OptionalField: String, CaseIterable, Hashable, Sendable, Comparable {
    /// EE only.
    case approvalsRequired
    /// EE only.
    case approvalsLeft
    /// Reviewer state (newer GitLab versions).
    case mergeRequestInteraction
    case failedJobsCount
    case autoMergeEnabled
    case detailedMergeStatus

    static func < (lhs: OptionalField, rhs: OptionalField) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The optional fields named by `undefinedField` errors, or nil when any error is something
    /// else (then the request really failed and must not be retried).
    static func undefinedFields(in errors: [GraphQLError]) -> Set<OptionalField>? {
        var fields = Set<OptionalField>()
        for error in errors {
            guard error.extensions?.code == "undefinedField",
                  let name = error.extensions?.fieldName,
                  let field = OptionalField(rawValue: name)
            else { return nil }
            fields.insert(field)
        }
        return fields.isEmpty ? nil : fields
    }
}

/// The exact GraphQL documents the app sends. Kept as plain strings so they can be printed and
/// verified against a real server (see the query-dump test).
enum GraphQLQueries {
    /// Page size per request.
    static let pageSize = 50
    /// Stop paginating a list after this many MRs.
    static let maxMergeRequestsPerList = 200
    /// Aliased `mergeRequest(id:)` lookups per request (20 cost ~125 of 250).
    static let lookupChunkSize = 20

    /// One page of one list. `$after` is the pagination cursor (null for the first page).
    static func mergeRequestList(_ list: MergeRequestList, omitting omitted: Set<OptionalField> = []) -> String {
        func optional(_ field: OptionalField, _ text: String) -> String { omitted.contains(field) ? "" : " " + text }
        let user = "id username name avatarUrl"
        let interaction = optional(.mergeRequestInteraction, "mergeRequestInteraction { reviewState approved }")
        let mrFields = "id iid title webUrl reference draft state createdAt updatedAt sourceBranch targetBranch"
            + " conflicts shouldBeRebased" + optional(.detailedMergeStatus, "detailedMergeStatus") + " approved"
            + optional(.approvalsRequired, "approvalsRequired") + optional(.approvalsLeft, "approvalsLeft")
            + optional(.autoMergeEnabled, "autoMergeEnabled")
            + " userNotesCount resolvableDiscussionsCount resolvedDiscussionsCount"
        return """
        query MergeRequestList($after: String) { \
        metadata { version } \
        currentUser { \(user) \
        \(list.rawValue)(state: opened, first: \(pageSize), sort: UPDATED_DESC, after: $after) { \
        pageInfo { hasNextPage endCursor } \
        nodes { \(mrFields) \
        project { name fullPath nameWithNamespace webUrl } \
        author { \(user) } \
        assignees { nodes { \(user) } } \
        reviewers { nodes { \(user)\(interaction) } } \
        approvedBy { nodes { \(user) } } \
        headPipeline { id status path\(optional(.failedJobsCount, "failedJobsCount")) detailedStatus { label } } \
        labels(first: 10) { nodes { title color } } \
        } } } }
        """
    }

    /// Token owner and server version (validation).
    static let tokenOwner = "query TokenOwner { metadata { version } currentUser { id username name avatarUrl } }"

    /// Current state of MRs that disappeared from every open list. Ids that are not plain
    /// merge request global ids are dropped (they are inlined, so they must be safe).
    /// Returns nil when no id is left.
    static func mergeRequestStates(ids: [String]) -> String? {
        let safe = ids.filter(isMergeRequestGlobalID)
        guard !safe.isEmpty else { return nil }
        let fields = safe.enumerated().map { index, id in
            "m\(index): mergeRequest(id: \"\(id)\") { id state mergeUser { id username } }"
        }
        return "query MergeRequestStates { " + fields.joined(separator: " ") + " }"
    }

    /// `gid://gitlab/MergeRequest/<digits>`.
    static func isMergeRequestGlobalID(_ id: String) -> Bool {
        let prefix = "gid://gitlab/MergeRequest/"
        guard id.hasPrefix(prefix) else { return false }
        let digits = id.dropFirst(prefix.count)
        return !digits.isEmpty && digits.count <= 20 && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
