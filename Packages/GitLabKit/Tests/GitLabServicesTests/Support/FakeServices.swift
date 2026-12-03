import Foundation
import GitLabCore
@testable import GitLabServices

@MainActor
final class FakeNotificationService: NotificationService {
    var status: NotificationAuthorization = .authorized
    var statusAfterRequest: NotificationAuthorization = .authorized
    /// System error a request reports (e.g. macOS refusing without asking).
    var errorAfterRequest: String?
    private(set) var posted: [NotificationContent] = []
    private(set) var activateCount = 0
    private(set) var requestCount = 0
    private var onOpen: (@MainActor @Sendable (URL, UUID?) -> Void)?

    func activate(onOpen: @escaping @MainActor @Sendable (URL, UUID?) -> Void) {
        activateCount += 1
        self.onOpen = onOpen
    }

    /// Simulates a click on a posted notification.
    func click(_ content: NotificationContent) {
        guard let url = content.url else { return }
        onOpen?(url, content.instanceID)
    }

    /// Simulates a click on a notification carrying arbitrary data.
    func click(url: URL, instanceID: UUID?) { onOpen?(url, instanceID) }
    func authorizationStatus() async -> NotificationAuthorization { status }
    func requestAuthorization() async -> NotificationPermissionResult {
        requestCount += 1
        status = statusAfterRequest
        return NotificationPermissionResult(granted: status.canDeliver, status: status, errorMessage: errorAfterRequest)
    }
    func post(_ content: NotificationContent) async { posted.append(content) }
    func clear() { posted.removeAll() }
}

/// Records URLs instead of opening them.
@MainActor
final class URLRecorder {
    var urls: [URL] = []
}

@MainActor
final class FakeLaunchAtLogin: LaunchAtLoginControlling {
    var isEnabled = false
    var failsToRegister = false
    private(set) var calls: [Bool] = []

    func setEnabled(_ enabled: Bool) throws {
        calls.append(enabled)
        if enabled && failsToRegister { throw NSError(domain: "SMAppServiceErrorDomain", code: 1) }
        isEnabled = enabled
    }
}

@MainActor
final class FakeSystemEvents: SystemEventSource {
    private var onWake: (@MainActor () -> Void)?
    private var onNetworkChange: (@MainActor () -> Void)?
    private(set) var isStarted = false

    func start(onWake: @escaping @MainActor () -> Void, onNetworkChange: @escaping @MainActor () -> Void) {
        self.onWake = onWake
        self.onNetworkChange = onNetworkChange
        isStarted = true
    }

    func stop() { isStarted = false }
    func fireWake() { onWake?() }
    func fireNetworkChange() { onNetworkChange?() }
}

/// Shared invented test data.
enum TestData {
    static let baseURL = URL(string: "https://gitlab.example.com")!
    static let instance = GitLabInstance(id: UUID(uuidString: "6F1D2C3B-0000-4000-8000-00000000AAAA")!, name: "Acme", baseURL: baseURL)
    static let me = GitLabUser(id: "gid://gitlab/User/1", username: "sam.rivera", name: "Sam Rivera")
    static let alex = GitLabUser(id: "gid://gitlab/User/2", username: "alex.kim", name: "Alex Kim")
    static let mia = GitLabUser(id: "gid://gitlab/User/3", username: "mia.chen", name: "Mia Chen")
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func mr(
        _ number: Int,
        roles: MergeRequestRoles = .author,
        author: GitLabUser = me,
        assignees: [GitLabUser] = [],
        reviewers: [Reviewer] = [Reviewer(user: alex, reviewState: .unreviewed)],
        approvedBy: [GitLabUser] = [],
        draft: Bool = false,
        pipeline: PipelineStatus? = .running,
        pipelineID: String? = "gid://gitlab/Ci::Pipeline/1",
        mergeStatus: DetailedMergeStatus = .notApproved,
        conflicts: Bool = false,
        shouldBeRebased: Bool = false,
        resolvable: Int = 0,
        resolved: Int = 0,
        autoMerge: Bool = false
    ) -> MergeRequest {
        MergeRequest(
            id: "gid://gitlab/MergeRequest/\(number)", instanceID: instance.id, iid: number, title: "Change \(number)",
            webURL: URL(string: "https://gitlab.example.com/platform/api-gateway/-/merge_requests/\(number)")!, draft: draft,
            createdAt: now.addingTimeInterval(-86_400), updatedAt: now.addingTimeInterval(-600), sourceBranch: "feature/\(number)",
            project: ProjectRef(name: "api-gateway", fullPath: "platform/api-gateway", nameWithNamespace: "Platform / API Gateway"),
            author: author, assignees: assignees, reviewers: reviewers, approvedBy: approvedBy, approved: !approvedBy.isEmpty,
            conflicts: conflicts, shouldBeRebased: shouldBeRebased, mergeStatus: mergeStatus,
            pipeline: pipeline.map { Pipeline(id: pipelineID, status: $0) }, resolvableThreads: resolvable, resolvedThreads: resolved,
            autoMergeEnabled: autoMerge, roles: roles
        )
    }

    static func snapshot(_ mrs: [MergeRequest], user: GitLabUser = me, at date: Date = now) -> InstanceSnapshot {
        InstanceSnapshot(instanceID: instance.id, user: user, mergeRequests: mrs, fetchedAt: date, gitLabVersion: "17.9.1")
    }
}
