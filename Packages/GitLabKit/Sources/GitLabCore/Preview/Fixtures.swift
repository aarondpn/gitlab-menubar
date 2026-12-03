import Foundation

/// Invented, realistic offline data covering every row state. Hosts are reserved example domains.
///
/// Primary instance "Acme" (https://gitlab.example.com, EE-style) and secondary instance
/// "Community" (https://git.example.org/gitlab — path prefix, CE-style). All dates are relative
/// to `now` so relative timestamps look natural in previews.
public enum Fixtures {
    // MARK: Instances

    public static let primaryInstanceID = UUID(uuidString: "6F1D2C3B-0000-4000-8000-0000000000A1")!
    public static let secondaryInstanceID = UUID(uuidString: "6F1D2C3B-0000-4000-8000-0000000000B2")!

    public static let primaryBaseURL = URL(string: "https://gitlab.example.com")!
    public static let secondaryBaseURL = URL(string: "https://git.example.org/gitlab")!

    /// "Acme" on gitlab.example.com.
    public static let primaryInstance = GitLabInstance(id: primaryInstanceID, name: "Acme", baseURL: primaryBaseURL, user: me)
    /// "Community" on git.example.org/gitlab (path prefix).
    public static let secondaryInstance = GitLabInstance(id: secondaryInstanceID, name: "Community", baseURL: secondaryBaseURL, user: meSecondary)

    // MARK: Users (primary instance)

    /// The token owner on the primary instance. Absolute avatar URL on the instance host.
    public static let me = GitLabUser(id: "gid://gitlab/User/101", username: "sam.rivera", name: "Sam Rivera",
                                      avatarURL: URL(string: "https://gitlab.example.com/uploads/-/system/user/avatar/101/avatar.png"))
    /// Relative avatar URL.
    public static let alex = GitLabUser(id: "gid://gitlab/User/102", username: "alex.kim", name: "Alex Kim",
                                        avatarURL: URL(string: "/uploads/-/system/user/avatar/102/avatar.png"))
    /// Avatar on a third-party host (never send the token there).
    public static let priya = GitLabUser(id: "gid://gitlab/User/103", username: "priya.n", name: "Priya Natarajan",
                                         avatarURL: URL(string: "https://avatars.example.net/avatar/5f1c2e?s=80&d=identicon"))
    /// No avatar.
    public static let jonas = GitLabUser(id: "gid://gitlab/User/104", username: "jweber", name: "Jonas Weber", avatarURL: nil)
    public static let mia = GitLabUser(id: "gid://gitlab/User/105", username: "mia.chen", name: "Mia Chen",
                                       avatarURL: URL(string: "/uploads/-/system/user/avatar/105/avatar.png"))
    public static let lucas = GitLabUser(id: "gid://gitlab/User/106", username: "lmartin", name: "Lucas Martin",
                                         avatarURL: URL(string: "https://gitlab.example.com/uploads/-/system/user/avatar/106/avatar.png"))
    public static let noah = GitLabUser(id: "gid://gitlab/User/107", username: "noah.fischer", name: "Noah Fischer", avatarURL: nil)
    /// Name with a diacritic (search must be diacritic-insensitive).
    public static let zoe = GitLabUser(id: "gid://gitlab/User/109", username: "zbauer", name: "Zoë Bauer",
                                       avatarURL: URL(string: "/uploads/-/system/user/avatar/109/avatar.png"))

    // MARK: Users (secondary instance)

    /// The token owner on the secondary instance. Relative avatar already containing the path prefix.
    public static let meSecondary = GitLabUser(id: "gid://gitlab/User/7", username: "srivera", name: "Sam Rivera",
                                               avatarURL: URL(string: "/gitlab/uploads/-/system/user/avatar/7/avatar.png"))
    /// Relative avatar WITHOUT the path prefix (resolution must add it).
    public static let kai = GitLabUser(id: "gid://gitlab/User/12", username: "kai.tanaka", name: "Kai Tanaka",
                                       avatarURL: URL(string: "/uploads/-/system/user/avatar/12/avatar.png"))
    /// Empty display name (UI must fall back to the username).
    public static let lena = GitLabUser(id: "gid://gitlab/User/15", username: "lena", name: "", avatarURL: nil)

    // MARK: Projects

    static let apiGateway = project("platform", "api-gateway", "Platform / API Gateway")
    static let billing = project("platform", "billing-service", "Platform / Billing Service")
    static let dashboard = project("web", "dashboard", "Web / Dashboard")
    static let iosApp = project("mobile", "ios-app", "Mobile / iOS App")
    static let terraform = project("infra", "terraform-modules", "Infrastructure / Terraform Modules")
    static let parser = project("oss", "parser", "Open Source / Parser", base: secondaryBaseURL)
    static let docsSite = project("oss", "docs-site", "Open Source / Docs Site", base: secondaryBaseURL)

    static func project(_ group: String, _ name: String, _ nameWithNamespace: String, base: URL = primaryBaseURL) -> ProjectRef {
        ProjectRef(name: name, fullPath: "\(group)/\(name)", nameWithNamespace: nameWithNamespace,
                   webURL: base.appending(path: "\(group)/\(name)"))
    }

    static let backend = MergeRequestLabel(title: "backend", color: "#1f75cb")
    static let frontend = MergeRequestLabel(title: "frontend", color: "#6699cc")
    static let needsReview = MergeRequestLabel(title: "needs-review", color: "#e9be74")
    static let security = MergeRequestLabel(title: "security", color: "#dc143c")
    static let observability = MergeRequestLabel(title: "observability", color: "#8fbc8f")
    static let breaking = MergeRequestLabel(title: "breaking change", color: "#cc338b")

    // MARK: Builders

    static func mr(
        _ number: Int, _ project: ProjectRef, _ title: String, instance: UUID = primaryInstanceID, base: URL = primaryBaseURL,
        now: Date, updated minutesAgo: Double, created daysAgo: Double = 3, draft: Bool = false, branch: String,
        author: GitLabUser, assignees: [GitLabUser] = [], reviewers: [Reviewer] = [], approvedBy: [GitLabUser] = [],
        approved: Bool = false, approvalsRequired: Int? = nil, approvalsLeft: Int? = nil, conflicts: Bool = false,
        shouldBeRebased: Bool = false, mergeStatus: DetailedMergeStatus, pipeline: PipelineStatus?, failedJobs: Int? = nil,
        pipelineLabel: String? = nil, notes: Int = 0, resolvable: Int = 0, resolved: Int = 0, autoMerge: Bool = false,
        labels: [MergeRequestLabel] = [], roles: MergeRequestRoles
    ) -> MergeRequest {
        let pipelineValue = pipeline.map { status in
            let prefix = base.path().hasSuffix("/") ? String(base.path().dropLast()) : base.path()
            return Pipeline(id: "gid://gitlab/Ci::Pipeline/\(9000 + number)", status: status,
                            webURL: URL(string: "\(prefix)/\(project.fullPath)/-/pipelines/\(9000 + number)"),
                            failedJobsCount: failedJobs, label: pipelineLabel)
        }
        return MergeRequest(
            id: "gid://gitlab/MergeRequest/\(50000 + number)", instanceID: instance, iid: number, reference: "!\(number)",
            title: title, webURL: base.appending(path: "\(project.fullPath)/-/merge_requests/\(number)"), draft: draft,
            createdAt: now.addingTimeInterval(-daysAgo * 86_400), updatedAt: now.addingTimeInterval(-minutesAgo * 60),
            sourceBranch: branch, targetBranch: "main", project: project, author: author, assignees: assignees,
            reviewers: reviewers, approvedBy: approvedBy, approved: approved, approvalsRequired: approvalsRequired,
            approvalsLeft: approvalsLeft, conflicts: conflicts, shouldBeRebased: shouldBeRebased, mergeStatus: mergeStatus,
            pipeline: pipelineValue, userNotesCount: notes, resolvableThreads: resolvable, resolvedThreads: resolved,
            autoMergeEnabled: autoMerge, labels: labels, roles: roles
        )
    }

    // MARK: Merge requests

    /// 14 MRs on the primary instance, one per interesting state (EE-style approvals where noted).
    public static func primaryMergeRequests(now: Date = .now) -> [MergeRequest] {
        [
            // Needs attention: review requested (UNREVIEWED), EE 0/2, pipeline running.
            mr(482, apiGateway, "Add rate limiting middleware to the public API", now: now, updated: 12, branch: "feature/rate-limiting",
               author: alex, assignees: [alex], reviewers: [Reviewer(user: me, reviewState: .unreviewed), Reviewer(user: priya, reviewState: .unreviewed)],
               approvalsRequired: 2, approvalsLeft: 2, mergeStatus: .notApproved, pipeline: .running, notes: 4,
               labels: [backend, needsReview], roles: .reviewer),
            // Needs attention: review in progress (REVIEW_STARTED), very long title, CE-style.
            mr(1290, billing, "Refactor invoice generation to support multi-currency line items, prorated credits and the new tax engine integration across all regions",
               now: now, updated: 64, created: 9, branch: "refactor/invoice-multi-currency-and-tax-engine", author: mia,
               reviewers: [Reviewer(user: me, reviewState: .reviewStarted)], mergeStatus: .discussionsNotResolved, pipeline: .success,
               notes: 23, resolvable: 5, resolved: 3, labels: [backend, breaking], roles: .reviewer),
            // Needs attention: re-review after approval was revoked (UNAPPROVED), EE 1/2, pipeline pending.
            mr(77, dashboard, "Dark mode for the analytics charts", now: now, updated: 180, branch: "feat/chart-dark-mode", author: lucas,
               reviewers: [Reviewer(user: me, reviewState: .unapproved), Reviewer(user: jonas, reviewState: .approved, approved: true)],
               approvedBy: [jonas], approvalsRequired: 2, approvalsLeft: 1, mergeStatus: .notApproved, pipeline: .pending,
               labels: [frontend], roles: .reviewer),
            // Needs attention: mine, pipeline failed (author + assignee merged into one entry).
            mr(479, apiGateway, "Migrate request logging to structured JSON", now: now, updated: 25, branch: "chore/structured-logging",
               author: me, assignees: [me], reviewers: [Reviewer(user: priya, reviewState: .unreviewed)], mergeStatus: .ciMustPass,
               pipeline: .failed, failedJobs: 2, pipelineLabel: "failed", notes: 2, labels: [backend, observability], roles: [.author, .assignee]),
            // Needs attention: mine, conflicts + needs rebase.
            mr(1284, billing, "Bump PostgreSQL driver to 42.7", now: now, updated: 2 * 24 * 60, created: 6, branch: "deps/pg-driver-42-7",
               author: me, reviewers: [Reviewer(user: alex, reviewState: .reviewed)], conflicts: true, shouldBeRebased: true,
               mergeStatus: .conflict, pipeline: .success, roles: .author),
            // Needs attention: mine, 3 unresolved threads + changes requested.
            mr(75, dashboard, "Persist table column widths per user", now: now, updated: 50, branch: "feat/persist-column-widths", author: me,
               reviewers: [Reviewer(user: mia, reviewState: .requestedChanges), Reviewer(user: noah, reviewState: .reviewed)],
               mergeStatus: .requestedChanges, pipeline: .success, notes: 11, resolvable: 4, resolved: 1, labels: [frontend], roles: .author),
            // Needs attention: mine, ready to merge, EE 2/2.
            mr(31, terraform, "Add lifecycle rules to the artifact bucket module", now: now, updated: 5, branch: "feat/bucket-lifecycle",
               author: me, assignees: [me], reviewers: [Reviewer(user: jonas, reviewState: .approved, approved: true), Reviewer(user: priya, reviewState: .approved, approved: true)],
               approvedBy: [jonas, priya], approved: true, approvalsRequired: 2, approvalsLeft: 0, mergeStatus: .mergeable,
               pipeline: .success, notes: 6, resolvable: 2, resolved: 2, roles: [.author, .assignee]),
            // Needs attention: assigned to me (someone else's), no reviewer.
            mr(212, iosApp, "Fix crash when opening a push notification with an expired session", now: now, updated: 240, branch: "fix/push-expired-session",
               author: alex, assignees: [me], mergeStatus: .notApproved, pipeline: .success, labels: [security], roles: .assignee),
            // Waiting: mine, many reviewers, waiting for review, pipeline running.
            mr(485, apiGateway, "Introduce OpenTelemetry tracing for outbound HTTP calls", now: now, updated: 8, branch: "feat/otel-outbound",
               author: me, reviewers: [
                   Reviewer(user: alex, reviewState: .unreviewed), Reviewer(user: priya, reviewState: .reviewStarted),
                   Reviewer(user: jonas, reviewState: .unreviewed), Reviewer(user: mia, reviewState: .unreviewed),
                   Reviewer(user: lucas, reviewState: .unreviewed), Reviewer(user: noah, reviewState: .unreviewed),
               ], mergeStatus: .ciStillRunning, pipeline: .running, notes: 1, labels: [backend, observability, needsReview], roles: .author),
            // Waiting: mine, waiting for approval (EE 1/2), auto-merge enabled.
            mr(1291, billing, "Expose invoice PDF download endpoint", now: now, updated: 360, branch: "feat/invoice-pdf",
               author: me, reviewers: [Reviewer(user: jonas, reviewState: .approved, approved: true), Reviewer(user: zoe, reviewState: .reviewed)],
               approvedBy: [jonas], approvalsRequired: 2, approvalsLeft: 1, mergeStatus: .notApproved, pipeline: .success,
               autoMerge: true, labels: [backend], roles: .author),
            // Waiting: I approved; CE-style (approved-by list only, no rules).
            mr(70, dashboard, "Upgrade charting library to v5", now: now, updated: 24 * 60, created: 5, branch: "deps/charts-v5", author: noah,
               reviewers: [Reviewer(user: me, reviewState: .approved, approved: true)], approvedBy: [me, mia], approved: true,
               mergeStatus: .mergeable, pipeline: .success, labels: [frontend], roles: .reviewer),
            // Waiting: I requested changes; pipeline canceled.
            mr(208, iosApp, "Cache avatars on disk", now: now, updated: 2 * 24 * 60 + 30, created: 8, branch: "feat/avatar-disk-cache", author: zoe,
               reviewers: [Reviewer(user: me, reviewState: .requestedChanges)], mergeStatus: .requestedChanges, pipeline: .canceled,
               notes: 7, resolvable: 2, resolved: 0, roles: .reviewer),
            // Draft: mine, manual pipeline, 1 unresolved thread.
            mr(486, apiGateway, "Draft: Experiment with HTTP/3 for the edge proxy", now: now, updated: 30, draft: true, branch: "spike/http3-edge",
               author: me, mergeStatus: .draftStatus, pipeline: .manual, notes: 2, resolvable: 1, resolved: 0, roles: .author),
            // Draft: mine, unknown server enum values everywhere.
            mr(33, terraform, "Draft: Split networking module by region", now: now, updated: 3 * 24 * 60, created: 12, draft: true,
               branch: "refactor/network-by-region", author: me, reviewers: [Reviewer(user: alex, reviewState: .unknown("REVIEW_DELEGATED"))],
               mergeStatus: .unknown("REGION_FREEZE_ACTIVE"), pipeline: .unknown("WAITING_FOR_QUOTA"), roles: .author),
        ]
    }

    /// 3 MRs on the secondary (path-prefixed, CE-style) instance.
    public static func secondaryMergeRequests(now: Date = .now) -> [MergeRequest] {
        [
            // Waiting: I reviewed (REVIEWED); pipeline skipped; author avatar relative without prefix.
            mr(58, parser, "Support streaming input in the tokenizer", instance: secondaryInstanceID, base: secondaryBaseURL, now: now,
               updated: 300, branch: "feat/streaming-tokenizer", author: kai, reviewers: [Reviewer(user: meSecondary, reviewState: .reviewed)],
               mergeStatus: .mergeable, pipeline: .skipped, roles: .reviewer),
            // Waiting: mine, pipeline created, waiting for review (reviewer with empty display name).
            mr(19, docsSite, "Document the plugin API", instance: secondaryInstanceID, base: secondaryBaseURL, now: now, updated: 20,
               branch: "docs/plugin-api", author: meSecondary, reviewers: [Reviewer(user: lena, reviewState: .unreviewed)],
               mergeStatus: .ciStillRunning, pipeline: .created, roles: .author),
            // Needs attention: review requested on a server without reviewState (nil), no failedJobsCount.
            mr(61, parser, "Fix off-by-one in line/column tracking", instance: secondaryInstanceID, base: secondaryBaseURL, now: now,
               updated: 120, branch: "fix/line-column-off-by-one", author: kai, reviewers: [Reviewer(user: meSecondary, reviewState: nil)],
               mergeStatus: .mergeable, pipeline: .success, roles: .reviewer),
        ]
    }

    // MARK: Snapshots

    /// The primary merge requests that do NOT need attention (waiting on others and drafts):
    /// "all caught up", but the list is not empty.
    public static func caughtUpMergeRequests(now: Date = .now) -> [MergeRequest] {
        primaryMergeRequests(now: now).filter { AttentionClassifier.classify($0, currentUser: me).section != .needsAttention }
    }

    /// Snapshot of the primary instance.
    public static func primarySnapshot(now: Date = .now, fetchedAt: Date? = nil, empty: Bool = false) -> InstanceSnapshot {
        primarySnapshot(now: now, fetchedAt: fetchedAt, mergeRequests: empty ? [] : primaryMergeRequests(now: now))
    }

    /// Snapshot of the primary instance with the given merge requests.
    public static func primarySnapshot(now: Date = .now, fetchedAt: Date? = nil, mergeRequests: [MergeRequest]) -> InstanceSnapshot {
        InstanceSnapshot(instanceID: primaryInstanceID, user: me, mergeRequests: mergeRequests,
                         fetchedAt: fetchedAt ?? now.addingTimeInterval(-40), gitLabVersion: "17.9.2-ee")
    }

    /// Snapshot of the secondary instance.
    public static func secondarySnapshot(now: Date = .now, fetchedAt: Date? = nil) -> InstanceSnapshot {
        InstanceSnapshot(instanceID: secondaryInstanceID, user: meSecondary, mergeRequests: secondaryMergeRequests(now: now),
                         fetchedAt: fetchedAt ?? now.addingTimeInterval(-55), gitLabVersion: "17.8.4")
    }

    /// A plausible validation result for `baseURL` (used by PreviewBackend).
    public static func tokenValidation(for baseURL: URL, now: Date = .now) -> TokenValidation {
        let isSecondary = baseURL.host() == secondaryBaseURL.host()
        return TokenValidation(user: isSecondary ? meSecondary : me, gitLabVersion: isSecondary ? "17.8.4" : "17.9.2-ee",
                               scopes: ["read_api"], expiresAt: now.addingTimeInterval(90 * 86_400), tokenName: "GitLab Menubar")
    }
}

// MARK: Notification permission

extension Fixtures {
    /// An invented home folder for the app-location fixtures.
    public static let homeDirectory = URL(filePath: "/Users/preview", directoryHint: .isDirectory)
    /// The app installed in /Applications.
    public static let installedAppLocation = AppInstallLocation(
        bundleURL: URL(filePath: "/Applications/GitLabMenubar.app", directoryHint: .isDirectory), homeDirectory: homeDirectory)
    /// The app started from ~/Downloads.
    public static let downloadedAppLocation = AppInstallLocation(
        bundleURL: URL(filePath: "/Users/preview/Downloads/GitLabMenubar.app", directoryHint: .isDirectory), homeDirectory: homeDirectory)
    /// macOS refusing a permission request without asking (as seen with duplicate app copies).
    public static let refusedPermissionResult = NotificationPermissionResult(
        granted: false, status: .notDetermined, errorMessage: "Notifications are not allowed for this application")
}
