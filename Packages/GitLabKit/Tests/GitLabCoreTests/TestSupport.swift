import Foundation
@testable import GitLabCore

enum TestData {
    static let instanceID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    static let instance = GitLabInstance(id: instanceID, name: "Test", baseURL: URL(string: "https://gitlab.example.com")!)
    static let me = GitLabUser(id: "gid://gitlab/User/1", username: "me", name: "Me Myself")
    static let other = GitLabUser(id: "gid://gitlab/User/2", username: "other", name: "Other Person")
    static let third = GitLabUser(id: "gid://gitlab/User/3", username: "third", name: "Third Person")
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A neutral MR: mine (author), not draft, reviewer pending, pipeline running, nothing wrong.
    static func mr(
        id: Int = 1,
        title: String = "Some change",
        roles: MergeRequestRoles = .author,
        author: GitLabUser? = nil,
        draft: Bool = false,
        reviewers: [Reviewer]? = nil,
        pipeline: PipelineStatus? = .running,
        conflicts: Bool = false,
        shouldBeRebased: Bool = false,
        mergeStatus: DetailedMergeStatus = .notApproved,
        resolvable: Int = 0,
        resolved: Int = 0,
        approvalsLeft: Int? = nil,
        autoMerge: Bool = false,
        updatedMinutesAgo: Double = 10,
        project: ProjectRef = ProjectRef(name: "proj", fullPath: "group/proj", nameWithNamespace: "Group / Proj"),
        sourceBranch: String = "feature/x",
        labels: [MergeRequestLabel] = []
    ) -> MergeRequest {
        MergeRequest(
            id: "gid://gitlab/MergeRequest/\(id)", instanceID: instanceID, iid: id, title: title,
            webURL: URL(string: "https://gitlab.example.com/group/proj/-/merge_requests/\(id)")!, draft: draft,
            createdAt: now.addingTimeInterval(-86_400), updatedAt: now.addingTimeInterval(-updatedMinutesAgo * 60),
            sourceBranch: sourceBranch, project: project, author: author ?? (roles.contains(.author) ? me : other),
            reviewers: reviewers ?? [Reviewer(user: other, reviewState: .unreviewed)],
            approvalsLeft: approvalsLeft, conflicts: conflicts, shouldBeRebased: shouldBeRebased, mergeStatus: mergeStatus,
            pipeline: pipeline.map { Pipeline(status: $0) }, resolvableThreads: resolvable, resolvedThreads: resolved,
            autoMergeEnabled: autoMerge, labels: labels, roles: roles
        )
    }

    static func classify(_ mr: MergeRequest) -> Attention {
        AttentionClassifier.classify(mr, currentUser: me)
    }

    static func reviewing(_ state: ReviewState?, approved: Bool = false) -> MergeRequest {
        mr(roles: .reviewer, reviewers: [Reviewer(user: me, reviewState: state, approved: approved)])
    }

    @MainActor
    static func model(_ scenario: PreviewScenario = .populated) -> AppModel {
        let model = AppModel(backend: PreviewBackend(scenario: scenario, simulatesLatency: false, now: now),
                             settingsStore: SettingsStore.inMemory())
        model.start()
        return model
    }
}
