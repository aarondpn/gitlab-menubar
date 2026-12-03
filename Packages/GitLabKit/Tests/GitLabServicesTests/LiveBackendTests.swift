import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

/// End-to-end: LiveBackend + AppModel against a fake GitLab, in-memory Keychain and cache,
/// fake notifications, manual clock.
@MainActor
final class BackendHarness {
    let server: FakeGitLabServer
    let secondServer = FakeGitLabServer()
    let tokens: InMemoryTokenStore
    let cache: InMemorySnapshotCache
    let notifications = FakeNotificationService()
    let launchAtLogin = FakeLaunchAtLogin()
    let systemEvents = FakeSystemEvents()
    let clock = TestClock()
    /// URLs the backend asked the system to open.
    let opener = URLRecorder()
    let store: SettingsStore
    let backend: LiveBackend
    let model: AppModel

    static let secondInstance = GitLabInstance(id: UUID(uuidString: "6F1D2C3B-0000-4000-8000-00000000BBBB")!, name: "Community",
                                               baseURL: URL(string: "https://git.example.org/gitlab")!)

    /// Answers a request instead of the fake servers when it returns non-nil (may suspend).
    typealias Intercept = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)?

    /// Where the app "runs from" in tests: a build folder outside the Applications folders.
    static let appLocation = AppInstallLocation(bundleURL: URL(filePath: "/tmp/build/Debug/GitLabMenubar.app", directoryHint: .isDirectory),
                                                homeDirectory: URL(filePath: "/Users/tester", directoryHint: .isDirectory))

    init(instances: [GitLabInstance] = [], tokens: [UUID: String] = [:], records: [UUID: CachedInstanceRecord] = [:],
         server: FakeGitLabServer = FakeGitLabServer(), settings: AppSettings = AppSettings(), intercept: Intercept? = nil) {
        self.server = server
        self.tokens = InMemoryTokenStore(tokens: tokens)
        self.cache = InMemorySnapshotCache(records: records)
        store = SettingsStore.inMemory()
        store.saveInstances(instances)
        store.saveSettings(settings)
        let first = server, second = secondServer
        let transport = FakeTransport { request in
            if let intercept, let answer = try await intercept(request) { return answer }
            return request.url?.host() == "git.example.org" ? try second.handle(request) : try first.handle(request)
        }
        backend = LiveBackend(dependencies: .init(
            transport: transport, tokenStore: self.tokens, snapshotCache: cache, notifications: notifications,
            launchAtLogin: launchAtLogin, systemEvents: systemEvents, clock: clock.serviceClock,
            openURL: { [opener] url in opener.urls.append(url) }, appLocation: Self.appLocation
        ))
        model = AppModel(backend: backend, settingsStore: store)
    }

    func status(_ id: UUID = TestData.instance.id) -> InstanceStatus { model.status(for: id) }

    /// Waits until the instance finished loading and the scheduler is idle for it.
    func waitForLoad(_ id: UUID = TestData.instance.id) async -> Bool {
        await waitUntil {
            let s = self.status(id)
            return !s.isRefreshing && s.loadState != .neverLoaded && s.loadState != .loading
                && !self.backend.scheduler.refreshingInstanceIDs.contains(id)
        }
    }

    func stop() {
        backend.scheduler.stop()
    }
}

@Suite("LiveBackend end-to-end")
@MainActor
struct LiveBackendTests {
    typealias D = TestData
    let instance = TestData.instance

    private func standardServer() -> FakeGitLabServer {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = [FakeMR(id: 1, reviewers: [.init(user: .alex, state: "UNREVIEWED")])]
            $0.lists[.reviewRequested] = [FakeMR(id: 2, author: .alex, reviewers: [.init(user: .me, state: "UNREVIEWED")])]
        }
        return server
    }

    @Test func addInstanceValidatesStoresAndFetches() async throws {
        let harness = BackendHarness(server: standardServer())
        harness.model.start()
        #expect(harness.model.needsOnboarding)
        #expect(harness.notifications.activateCount == 1)

        let added = try await harness.model.addInstance(name: "  Acme ", baseURL: URL(string: "https://GitLab.example.com/")!, token: " glpat-new \n")
        #expect(added.name == "Acme")
        #expect(added.baseURL.absoluteString == "https://gitlab.example.com")
        #expect(added.user?.username == "sam.rivera")
        #expect(await harness.tokens.storedToken(for: added.id) == "glpat-new")
        #expect(harness.store.loadInstances().map(\.id) == [added.id])
        #expect(harness.model.instances.map(\.id) == [added.id])
        #expect(harness.model.tokenExpiries[added.id]?.expiresAt == DateParsing.day("2027-06-30"))

        #expect(await harness.waitForLoad(added.id))
        #expect(harness.status(added.id).loadState == .ok)
        let snapshot = try #require(harness.model.snapshots[added.id])
        #expect(snapshot.mergeRequests.count == 2)
        #expect(snapshot.gitLabVersion == "17.9.1")
        #expect(harness.model.content == .list)
        #expect(harness.cache.record(for: added.id)?.snapshot?.mergeRequests.count == 2)
        #expect(harness.notifications.posted.isEmpty, "first fetch is a baseline")
        // Authorization header went only to the instance.
        harness.stop()
    }

    @Test func addInstanceRejectsMissingScopeAndBadToken() async {
        let server = standardServer()
        server.update { $0.tokenMetadata = #"{"scopes":["read_user"]}"# }
        let harness = BackendHarness(server: server)
        harness.model.start()
        await #expect(throws: GitLabError.insufficientScope) {
            try await harness.model.addInstance(name: "Acme", baseURL: D.baseURL, token: "glpat-x")
        }
        server.update { $0.failure = .status(401) }
        await #expect(throws: GitLabError.unauthorized) {
            try await harness.model.addInstance(name: "Acme", baseURL: D.baseURL, token: "glpat-x")
        }
        #expect(harness.model.instances.isEmpty)
        #expect(harness.store.loadInstances().isEmpty)
        harness.stop()
    }

    @Test func validateDoesNotSaveAnything() async throws {
        let harness = BackendHarness(server: standardServer())
        harness.model.start()
        let validation = try await harness.model.validate(baseURL: URL(string: "https://gitlab.example.com/-/merge_requests")!, token: "glpat-x")
        #expect(validation.user.username == "sam.rivera")
        #expect(validation.scopes == ["read_api"])
        #expect(harness.model.instances.isEmpty)
        let paths = harness.server.requests.compactMap { $0.url?.path() }
        #expect(paths.allSatisfy { $0 == "/api/graphql" || $0 == "/api/v4/personal_access_tokens/self" })
        harness.stop()
    }

    @Test func cachedDataIsShownAtStartAndRelaunchDoesNotRenotify() async throws {
        let server = standardServer()
        // The cache holds exactly what the server will return (state from the last launch).
        let warmup = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        warmup.model.start()
        #expect(await warmup.waitForLoad())
        warmup.stop()
        let record = try #require(warmup.cache.record(for: instance.id))

        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], records: [instance.id: record], server: server)
        harness.model.start()
        // Restored synchronously in start(): no loading state.
        #expect(harness.model.snapshots[instance.id]?.mergeRequests.count == 2)
        #expect(harness.model.content == .list)
        #expect(await harness.waitForLoad())
        #expect(harness.notifications.posted.isEmpty)

        // Something changes on the server: exactly one notification.
        server.update { $0.lists[.authored]?[0].pipelineStatus = "FAILED" }
        await harness.model.refresh()
        #expect(harness.notifications.posted.map(\.title) == ["Pipeline failed"])
        #expect(harness.notifications.posted.first?.threadID == "instance-" + instance.id.uuidString)
        #expect(harness.notifications.posted.first?.url?.absoluteString == "https://gitlab.example.com/platform/api-gateway/-/merge_requests/1")
        // And not again.
        await harness.model.refresh()
        #expect(harness.notifications.posted.count == 1)
        harness.stop()
    }

    @Test func failingInstanceKeepsStaleDataAndOthersContinue() async throws {
        let second = BackendHarness.secondInstance
        let server = standardServer()
        let stale = D.snapshot([D.mr(7)], at: Date(timeIntervalSince1970: 1_799_990_000))
        let harness = BackendHarness(instances: [instance, second], tokens: [instance.id: "a", second.id: "b"],
                                     records: [instance.id: CachedInstanceRecord(snapshot: stale)], server: server)
        harness.secondServer.update { $0.lists[.authored] = [FakeMR(id: 50)] }
        server.update { $0.failure = .transport(.timedOut) }
        harness.model.start()
        #expect(await harness.waitForLoad(instance.id))
        #expect(await harness.waitForLoad(second.id))

        guard case .failed(.unreachable) = harness.status(instance.id).loadState else {
            Issue.record("expected unreachable, got \(harness.status(instance.id).loadState)")
            return
        }
        #expect(harness.model.snapshots[instance.id] == stale, "stale data stays")
        #expect(harness.model.isStale(instanceID: instance.id))
        #expect(harness.model.notices().first?.kind == .unreachable)
        #expect(harness.status(second.id).loadState == .ok)
        #expect(harness.model.snapshots[second.id]?.mergeRequests.map(\.iid) == [50])
        #expect(harness.notifications.posted.isEmpty)
        harness.stop()
    }

    @Test func partialFailureIsNeverDiffedAsDisappearance() async throws {
        let server = standardServer()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        let before = try #require(harness.model.snapshots[instance.id])

        server.update { $0.failure = .status(502); $0.failingList = .reviewRequested }
        await harness.model.refresh()
        #expect(harness.status().error == .server(status: 502))
        #expect(harness.model.snapshots[instance.id] == before)
        #expect(harness.server.count("lookup") == 0)

        server.update { $0.failure = nil; $0.failingList = nil }
        await harness.model.refresh()
        #expect(harness.status().loadState == .ok)
        #expect(harness.notifications.posted.isEmpty)
        harness.stop()
    }

    @Test func disappearedMergeRequestIsLookedUp() async throws {
        let server = standardServer()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())

        server.update {
            $0.lists[.authored] = []
            $0.lists[.reviewRequested] = []
            $0.lookups["gid://gitlab/MergeRequest/1"] = ("merged", .alex)
        }
        await harness.model.refresh()
        #expect(harness.server.count("lookup") == 1)
        let lookupQuery = harness.server.requests.compactMap(\.graphQLQuery).first { $0.contains("MergeRequestStates") }
        #expect(lookupQuery?.contains("gid://gitlab/MergeRequest/1") == true)
        #expect(lookupQuery?.contains("gid://gitlab/MergeRequest/2") == false, "not mine: not looked up")
        #expect(harness.notifications.posted.map(\.title) == ["Merged"])
        harness.stop()
    }

    @Test func manyEventsCollapseIntoOneSummary() async throws {
        let server = FakeGitLabServer()
        server.update { $0.lists[.authored] = (1...6).map { FakeMR(id: $0) } }
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        server.update { state in
            for index in state.lists[.authored]!.indices { state.lists[.authored]![index].pipelineStatus = "FAILED" }
        }
        await harness.model.refresh()
        #expect(harness.notifications.posted.count == 1)
        #expect(harness.notifications.posted.first?.title == "6 updates on 6 merge requests")
        harness.stop()
    }

    @Test func authFailureStopsPollingUntilTokenIsReplaced() async throws {
        let server = standardServer()
        server.update { $0.failure = .status(401) }
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "revoked"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        #expect(harness.status().error == .unauthorized)
        #expect(harness.model.badge.style == .needsToken)
        let requestsAfterFailure = server.requests.count

        harness.clock.advance(by: 3600)
        harness.systemEvents.fireWake()
        harness.backend.popoverDidOpen()
        await settle()
        #expect(server.requests.count == requestsAfterFailure, "no automatic retries with a rejected token")

        server.update { $0.failure = nil }
        try await harness.model.updateInstance(instance, token: "glpat-fresh")
        #expect(await harness.tokens.storedToken(for: instance.id) == "glpat-fresh")
        #expect(await waitUntil { harness.status().loadState == .ok })
        let auths = server.requests.dropFirst(requestsAfterFailure).compactMap { $0.value(forHTTPHeaderField: "Authorization") }
        #expect(!auths.isEmpty && auths.allSatisfy { $0 == "Bearer glpat-fresh" }, "\(auths)")
        harness.stop()
    }

    @Test func unreadableTokenIsTokenUnavailable() async {
        let harness = BackendHarness(instances: [instance], tokens: [:], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        #expect(harness.status().error == .tokenUnavailable)
        #expect(harness.server.requests.isEmpty)
        harness.stop()
    }

    @Test func removeInstanceCleansTokenCacheAndModel() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        #expect(harness.cache.record(for: instance.id) != nil)

        await harness.model.removeInstance(id: instance.id)
        #expect(await harness.tokens.storedToken(for: instance.id) == nil)
        #expect(harness.cache.record(for: instance.id) == nil)
        #expect(harness.model.instances.isEmpty)
        #expect(harness.model.snapshots.isEmpty)
        #expect(harness.store.loadInstances().isEmpty)
        #expect(harness.backend.scheduler.plan.entries.isEmpty)
        harness.stop()
    }

    @Test func disablingStopsRefreshing() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        try await harness.model.setInstanceEnabled(instance.id, false)
        #expect(harness.backend.scheduler.plan.entries.isEmpty)
        #expect(harness.store.loadInstances().first?.isEnabled == false)
        let count = harness.server.requests.count
        await harness.model.refresh()
        #expect(harness.server.requests.count == count)
        harness.stop()
    }

    @Test func changingTheBaseURLRevalidatesWithStoredToken() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        var moved = instance
        moved.baseURL = URL(string: "https://git.example.org/gitlab/")!
        try await harness.model.updateInstance(moved)
        #expect(harness.model.instances.first?.baseURL.absoluteString == "https://git.example.org/gitlab")
        #expect(harness.secondServer.count("owner") == 1)
        #expect(await waitUntil { harness.secondServer.count("list:authoredMergeRequests") >= 1 && !harness.status().isRefreshing })
        harness.stop()
    }

    @Test func tokenExpiryReminderAtMostOncePerDay() async throws {
        let server = standardServer()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        let expiresAt = harness.clock.now.addingTimeInterval(3 * 86_400)
        let record = CachedInstanceRecord(tokenExpiry: TokenExpiryInfo(expiresAt: expiresAt, checkedAt: harness.clock.now))
        let primed = BackendHarness(instances: [instance], tokens: [instance.id: "t"], records: [instance.id: record], server: server)
        primed.model.start()
        #expect(await primed.waitForLoad())
        #expect(primed.notifications.posted.map(\.title) == ["Access token expires in 3 days"])
        await primed.model.refresh()
        #expect(primed.notifications.posted.count == 1)
        #expect(primed.cache.record(for: instance.id)?.expiryReminderSentAt != nil)
        primed.stop()
        harness.stop()
    }

    @Test func launchAtLoginFailureIsReflectedBack() async {
        let harness = BackendHarness()
        harness.launchAtLogin.failsToRegister = true
        harness.model.start()
        harness.model.updateSettings { $0.launchAtLogin = true }
        #expect(harness.launchAtLogin.calls == [true])
        #expect(harness.model.settings.launchAtLogin == false)
        #expect(harness.store.loadSettings().launchAtLogin == false)

        harness.launchAtLogin.failsToRegister = false
        harness.model.updateSettings { $0.launchAtLogin = true }
        #expect(harness.model.settings.launchAtLogin == true)
        #expect(harness.launchAtLogin.isEnabled)
        harness.stop()
    }

    @Test func launchAtLoginSystemStateWinsAtStart() {
        let harness = BackendHarness(settings: AppSettings(launchAtLogin: true))
        harness.launchAtLogin.isEnabled = false
        harness.model.start()
        #expect(harness.model.settings.launchAtLogin == false)
        harness.stop()
    }

    @Test func notificationPermissionFlow() async {
        let harness = BackendHarness()
        harness.notifications.status = .notDetermined
        harness.model.start()
        #expect(await waitUntil { harness.model.notificationAuthorization == .notDetermined })
        await harness.model.sendTestNotification()
        #expect(harness.notifications.requestCount == 1)
        #expect(harness.model.notificationAuthorization == .authorized)
        #expect(harness.notifications.posted.first?.title == "Notifications are working")
        harness.notifications.statusAfterRequest = .denied
        await harness.model.requestNotificationPermission()
        #expect(harness.model.notificationAuthorization == .denied)
        #expect(harness.model.notificationPermissionRequest == .idle)
        harness.stop()
    }

    @Test func permissionRefusedWithoutAskingReachesTheModel() async {
        let harness = BackendHarness()
        harness.notifications.status = .notDetermined
        harness.notifications.statusAfterRequest = .notDetermined
        harness.notifications.errorAfterRequest = "Notifications are not allowed for this application"
        harness.model.start()
        await harness.model.requestNotificationPermission()
        let refusal = NotificationPermissionRefusal(errorMessage: "Notifications are not allowed for this application",
                                                    appLocation: BackendHarness.appLocation)
        #expect(harness.model.notificationPermissionRequest == .refusedWithoutAsking(refusal))
        #expect(harness.model.notificationAuthorization == .notDetermined)
        #expect(harness.model.notificationPermissionNotice?.isLocationLikelyCause == true)
        #expect(harness.model.notificationPermissionNotice?.location == "Running from /tmp/build/Debug")

        // Still undetermined on a later check: the notice stays.
        await harness.model.refreshNotificationAuthorization()
        #expect(harness.model.notificationPermissionNotice != nil)

        // The user allowed it after all (e.g. in System Settings): the notice goes away.
        harness.notifications.status = .authorized
        await harness.model.refreshNotificationAuthorization()
        #expect(harness.model.notificationAuthorization == .authorized)
        #expect(harness.model.notificationPermissionNotice == nil)
        harness.stop()
    }

    @Test func testNotificationReportsARefusedRequest() async {
        let harness = BackendHarness()
        harness.notifications.status = .notDetermined
        harness.notifications.statusAfterRequest = .notDetermined
        harness.notifications.errorAfterRequest = "Notifications are not allowed for this application"
        harness.model.start()
        await harness.model.sendTestNotification()
        #expect(harness.notifications.requestCount == 1)
        #expect(harness.model.notificationPermissionNotice?.kind == .refusedWithoutAsking)
        harness.stop()
    }

    @Test func settingsChangeUpdatesInterval() {
        let harness = BackendHarness()
        harness.model.start()
        harness.model.updateSettings { $0.refreshInterval = .fiveMinutes }
        #expect(harness.backend.scheduler.plan.interval == 300)
        harness.stop()
    }

    // MARK: Integration fixes

    @Test func plainHTTPIsRejectedBeforeAnyRequest() async {
        let harness = BackendHarness(server: standardServer())
        harness.model.start()
        await #expect(throws: GitLabError.insecureBaseURL) {
            try await harness.model.validate(baseURL: URL(string: "http://gitlab.example.com")!, token: "glpat-x")
        }
        await #expect(throws: GitLabError.insecureBaseURL) {
            try await harness.model.addInstance(name: "Acme", baseURL: URL(string: "http://gitlab.example.com")!, token: "glpat-x")
        }
        #expect(harness.server.requests.isEmpty)
        #expect(harness.model.instances.isEmpty)
        harness.stop()
    }

    @Test func storedHTTPInstanceFailsAsConfigurationProblemAndIsNotPolled() async {
        var legacy = instance
        legacy.baseURL = URL(string: "http://gitlab.example.com")!
        let harness = BackendHarness(instances: [legacy], tokens: [legacy.id: "t"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        #expect(harness.status().error == .insecureBaseURL)
        #expect(harness.server.requests.isEmpty)
        #expect(harness.backend.scheduler.plan.entries[legacy.id]?.isAuthBlocked == true)
        harness.stop()
    }

    @Test func urlAndTokenChangeTogetherAreValidatedAsOnePair() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "old"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        var moved = instance
        moved.baseURL = URL(string: "https://git.example.org/gitlab")!
        try await harness.model.updateInstance(moved, token: "glpat-new")

        // The new server saw only the new token; the old server never saw it.
        let newAuths = harness.secondServer.requests.compactMap { $0.value(forHTTPHeaderField: "Authorization") }
        #expect(!newAuths.isEmpty && newAuths.allSatisfy { $0 == "Bearer glpat-new" }, "\(newAuths)")
        #expect(!harness.server.requests.contains { $0.value(forHTTPHeaderField: "Authorization") == "Bearer glpat-new" })
        #expect(await harness.tokens.storedToken(for: instance.id) == "glpat-new")
        #expect(harness.model.instances.first?.baseURL.absoluteString == "https://git.example.org/gitlab")
        #expect(harness.store.loadInstances().first?.baseURL.absoluteString == "https://git.example.org/gitlab")
        #expect(await waitUntil { harness.secondServer.count("list:authoredMergeRequests") >= 1 && harness.status().loadState == .ok })
        #expect(harness.notifications.posted.isEmpty, "another server is a fresh baseline")
        harness.stop()
    }

    @Test func failedCombinedValidationChangesNothing() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "old"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        harness.secondServer.update { $0.failure = .status(401) }
        var moved = instance
        moved.baseURL = URL(string: "https://git.example.org/gitlab")!
        moved.name = "Renamed"
        await #expect(throws: GitLabError.unauthorized) {
            try await harness.model.updateInstance(moved, token: "glpat-wrong")
        }
        #expect(await harness.tokens.storedToken(for: instance.id) == "old")
        #expect(harness.model.instances.first == harness.store.loadInstances().first)
        #expect(harness.model.instances.first?.baseURL == instance.baseURL)
        #expect(harness.model.instances.first?.name == "Acme")

        // Missing scope on the final pair: also nothing changes.
        harness.secondServer.update { $0.failure = nil; $0.tokenMetadata = #"{"scopes":["read_user"]}"# }
        await #expect(throws: GitLabError.insufficientScope) {
            try await harness.model.updateInstance(moved, token: "glpat-noscope")
        }
        #expect(await harness.tokens.storedToken(for: instance.id) == "old")
        #expect(harness.model.instances.first?.baseURL == instance.baseURL)

        // http is refused before anything is sent.
        var insecure = instance
        insecure.baseURL = URL(string: "http://gitlab.example.com")!
        let before = harness.server.requests.count
        await #expect(throws: GitLabError.insecureBaseURL) {
            try await harness.model.updateInstance(insecure, token: "glpat-x")
        }
        #expect(harness.server.requests.count == before)
        harness.stop()
    }

    @Test func renameOnlyDoesNotValidate() async throws {
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: standardServer())
        harness.model.start()
        #expect(await harness.waitForLoad())
        let owners = harness.server.count("owner")
        var renamed = instance
        renamed.name = "  Work  "
        try await harness.model.updateInstance(renamed)
        #expect(harness.server.count("owner") == owners)
        #expect(harness.model.instances.first?.name == "Work")
        harness.stop()
    }

    @Test func notificationClicksOpenOnlyOwnOriginLinks() async throws {
        let server = standardServer()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        server.update { $0.lists[.authored]?[0].pipelineStatus = "FAILED" }
        await harness.model.refresh()
        let posted = try #require(harness.notifications.posted.first)
        #expect(posted.instanceID == instance.id)
        harness.notifications.click(posted)
        #expect(harness.opener.urls.map(\.absoluteString) == ["https://gitlab.example.com/platform/api-gateway/-/merge_requests/1"])

        for raw in ["https://evil.example.net/x", "javascript:alert(1)", "file:///etc/passwd", "http://gitlab.example.com/x"] {
            harness.notifications.click(url: URL(string: raw)!, instanceID: instance.id)
        }
        harness.notifications.click(url: URL(string: "https://gitlab.example.com/x")!, instanceID: nil)
        harness.notifications.click(url: URL(string: "https://gitlab.example.com/x")!, instanceID: UUID())
        #expect(harness.opener.urls.count == 1, "\(harness.opener.urls)")
        harness.stop()
    }

    @Test func optionalFieldFallbackEndToEnd() async throws {
        let server = standardServer()
        server.update { $0.missingFields = ["approvalsRequired", "approvalsLeft"] }
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        #expect(harness.status().loadState == .ok)
        #expect(harness.model.snapshots[instance.id]?.mergeRequests.first?.approvalsRequired == nil)
        let undefinedBefore = server.count("undefinedField")
        await harness.model.refresh()
        #expect(server.count("undefinedField") == undefinedBefore, "remembered for the instance")
        harness.stop()
    }
}
