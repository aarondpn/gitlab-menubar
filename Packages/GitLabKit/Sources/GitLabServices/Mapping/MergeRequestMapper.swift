import Foundation
import GitLabCore

/// How much of a fetch can be trusted for notifications. A fetch can succeed and still miss
/// merge requests (nodes GitLab returned as null after a resolver error, nodes that could not be
/// decoded or mapped, lists cut off at the cap) or carry merge requests with partly missing data.
struct FetchCompleteness: Hashable, Sendable {
    /// Lists that may be missing merge requests (truncated, null / undecodable / unmappable nodes).
    var incompleteLists: Set<MergeRequestList> = []
    /// Lists that needed more than one page: an MR updated while paging can move to a page that
    /// was already read and be missed in this fetch.
    var pagedLists: Set<MergeRequestList> = []
    /// Merge requests (GraphQL ids) returned with errors inside their data (fields may be null).
    var partialIDs: Set<String> = []

    var isComplete: Bool { incompleteLists.isEmpty && partialIDs.isEmpty }

    mutating func formUnion(_ other: FetchCompleteness) {
        incompleteLists.formUnion(other.incompleteLists)
        pagedLists.formUnion(other.pagedLists)
        partialIDs.formUnion(other.partialIDs)
    }
}

/// Raw result of fetching the three lists of one instance.
struct FetchedMergeRequests: Sendable {
    var user: UserDTO
    var gitLabVersion: String?
    var lists: [MergeRequestList: [MergeRequestDTO]]
    /// Lists that hit `GraphQLQueries.maxMergeRequestsPerList`.
    var truncatedLists: Set<MergeRequestList> = []
    /// What the fetch may be missing (includes `truncatedLists`).
    var completeness = FetchCompleteness()
}

/// Turns GraphQL DTOs into core models. Pure; tolerant of nulls and unknown enum values.
enum MergeRequestMapper {
    /// Builds the snapshot: maps every list, merges duplicates into one entry per MR with the
    /// union of roles (core helper), keeps the server order (authored, assigned, review requested).
    /// Returns nil when the current user can't be mapped (then the refresh failed).
    static func snapshot(from fetched: FetchedMergeRequests, instance: GitLabInstance, fetchedAt: Date) -> InstanceSnapshot? {
        mapped(from: fetched, instance: instance, fetchedAt: fetchedAt)?.snapshot
    }

    /// The snapshot plus the fetch's completeness, extended by lists with nodes that could not be
    /// mapped (no id, no usable URL).
    static func mapped(from fetched: FetchedMergeRequests, instance: GitLabInstance,
                       fetchedAt: Date) -> (snapshot: InstanceSnapshot, completeness: FetchCompleteness)? {
        guard let user = user(from: fetched.user) else { return nil }
        var completeness = fetched.completeness
        completeness.incompleteLists.formUnion(fetched.truncatedLists)
        var all: [MergeRequest] = []
        for list in MergeRequestList.allCases {
            for dto in fetched.lists[list] ?? [] {
                if let mr = mergeRequest(from: dto, role: list.role, instance: instance, fetchedAt: fetchedAt) {
                    all.append(mr)
                } else {
                    completeness.incompleteLists.insert(list)
                }
            }
        }
        let snapshot = InstanceSnapshot(instanceID: instance.id, user: user, mergeRequests: MergeRequest.mergingDuplicates(all),
                                        fetchedAt: fetchedAt, gitLabVersion: nonEmpty(fetched.gitLabVersion))
        return (snapshot, completeness)
    }

    /// Maps one MR node. Returns nil when it lacks an id or any usable web URL.
    static func mergeRequest(from dto: MergeRequestDTO, role: MergeRequestRoles, instance: GitLabInstance, fetchedAt: Date) -> MergeRequest? {
        guard let id = nonEmpty(dto.id) else { return nil }
        let iid = dto.iid?.value ?? referenceNumber(dto.reference) ?? 0
        let project = project(from: dto.project, instance: instance)
        guard let webURL = webURL(of: dto, iid: iid, project: project, instance: instance) else { return nil }
        let created = DateParsing.timestamp(dto.createdAt)
        let updated = DateParsing.timestamp(dto.updatedAt)
        return MergeRequest(
            id: id,
            instanceID: instance.id,
            iid: iid,
            reference: nonEmpty(dto.reference),
            title: dto.title ?? "",
            webURL: webURL,
            draft: dto.draft ?? false,
            state: dto.state.map(MergeRequestState.init(rawValue:)) ?? .opened,
            createdAt: created ?? updated ?? fetchedAt,
            updatedAt: updated ?? created ?? fetchedAt,
            sourceBranch: dto.sourceBranch ?? "",
            targetBranch: dto.targetBranch ?? "",
            project: project,
            author: user(from: dto.author) ?? unknownUser,
            assignees: (dto.assignees?.elements ?? []).compactMap { user(from: $0) },
            reviewers: (dto.reviewers?.elements ?? []).compactMap(reviewer(from:)),
            approvedBy: (dto.approvedBy?.elements ?? []).compactMap { user(from: $0) },
            approved: dto.approved ?? false,
            approvalsRequired: dto.approvalsRequired?.value,
            approvalsLeft: dto.approvalsLeft?.value,
            conflicts: dto.conflicts ?? false,
            shouldBeRebased: dto.shouldBeRebased ?? false,
            mergeStatus: dto.detailedMergeStatus.map(DetailedMergeStatus.init(rawValue:)) ?? .unchecked,
            pipeline: pipeline(from: dto.headPipeline),
            userNotesCount: max(0, dto.userNotesCount?.value ?? 0),
            resolvableThreads: max(0, dto.resolvableDiscussionsCount?.value ?? 0),
            resolvedThreads: max(0, dto.resolvedDiscussionsCount?.value ?? 0),
            autoMergeEnabled: dto.autoMergeEnabled ?? false,
            labels: (dto.labels?.elements ?? []).compactMap { label in
                nonEmpty(label.title).map { MergeRequestLabel(title: $0, color: label.color ?? "") }
            },
            roles: role
        )
    }

    /// Maps a user. Needs at least an id or a username. The avatar URL is kept as delivered
    /// (it may be relative); the UI resolves it with the instance.
    static func user(from dto: UserDTO?) -> GitLabUser? {
        guard let dto else { return nil }
        let id = dto.id ?? ""
        let username = dto.username ?? ""
        guard !id.isEmpty || !username.isEmpty else { return nil }
        return GitLabUser(id: id, username: username, name: dto.name ?? "", avatarURL: url(dto.avatarUrl))
    }

    /// Placeholder author for MRs whose author is not visible (deleted user, null author).
    static let unknownUser = GitLabUser(id: "", username: "", name: "Unknown user")

    static func reviewer(from dto: ReviewerDTO) -> Reviewer? {
        guard let user = user(from: dto.user) else { return nil }
        let interaction = dto.mergeRequestInteraction
        return Reviewer(user: user,
                        reviewState: interaction?.reviewState.flatMap(nonEmpty).map(ReviewState.init(rawValue:)),
                        approved: interaction?.approved ?? false)
    }

    static func pipeline(from dto: PipelineDTO?) -> Pipeline? {
        guard let dto else { return nil }
        let status = nonEmpty(dto.status).map(PipelineStatus.init(rawValue:)) ?? .unknown("UNKNOWN")
        return Pipeline(id: nonEmpty(dto.id), status: status, webURL: url(dto.path),
                        failedJobsCount: dto.failedJobsCount?.value, label: nonEmpty(dto.detailedStatus?.label))
    }

    static func project(from dto: ProjectDTO?, instance: GitLabInstance) -> ProjectRef {
        let fullPath = dto?.fullPath ?? ""
        let fallbackName = fullPath.split(separator: "/").last.map(String.init) ?? ""
        let name = nonEmpty(dto?.name) ?? (fallbackName.isEmpty ? "Unknown project" : fallbackName)
        return ProjectRef(name: name, fullPath: fullPath, nameWithNamespace: nonEmpty(dto?.nameWithNamespace) ?? name,
                          webURL: instance.resolve(url(dto?.webUrl)))
    }

    // MARK: Helpers

    private static func webURL(of dto: MergeRequestDTO, iid: Int, project: ProjectRef, instance: GitLabInstance) -> URL? {
        if let resolved = instance.resolve(url(dto.webUrl)) { return resolved }
        guard iid > 0, let projectURL = project.webURL else { return nil }
        return projectURL.appending(path: "-/merge_requests/\(iid)")
    }

    private static func referenceNumber(_ reference: String?) -> Int? {
        guard let reference, let bang = reference.lastIndex(of: "!") else { return nil }
        return Int(reference[reference.index(after: bang)...])
    }

    static func url(_ string: String?) -> URL? {
        guard let string = nonEmpty(string?.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return URL(string: string)
    }

    static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }
}
