import Foundation
import Testing
@testable import GitLabCore

@Suite("Search")
struct SearchTests {
    let mr = TestData.mr(id: 482, title: "Add rate limiting middleware",
                         author: GitLabUser(id: "gid://gitlab/User/9", username: "zbauer", name: "Zoë Bauer"),
                         project: ProjectRef(name: "api-gateway", fullPath: "platform/api-gateway", nameWithNamespace: "Platform / API Gateway"),
                         sourceBranch: "feature/rate-limiting", labels: [MergeRequestLabel(title: "security", color: "#f00")])

    @Test("Matches title, project, branch, author, reference, labels", arguments: [
        "rate", "RATE LIMIT", "api-gateway", "platform/api", "Platform / API", "feature/rate", "main",
        "zbauer", "@zbauer", "zoe", "Bauer", "!482", "482", "platform/api-gateway!482", "security", "  rate   gateway ",
    ])
    func matches(query: String) {
        #expect(MergeRequestSearch.matches(mr, query: query))
    }

    @Test("Rejects non-matching queries", arguments: ["billing", "!483", "rate billing", "alex"])
    func rejects(query: String) {
        #expect(!MergeRequestSearch.matches(mr, query: query))
    }

    @Test func blankQueryMatchesEverything() {
        #expect(MergeRequestSearch.matches(mr, query: ""))
        #expect(MergeRequestSearch.matches(mr, query: "   "))
    }

    @Test func roleFilters() {
        #expect(RoleFilter.all.includes(.reviewer))
        #expect(RoleFilter.toReview.includes([.author, .reviewer]))
        #expect(!RoleFilter.toReview.includes(.author))
        #expect(RoleFilter.mine.includes(.assignee))
        #expect(!RoleFilter.mine.includes(.reviewer))
    }
}

@Suite("AppModel")
@MainActor
struct AppModelTests {
    @Test func populatedSectionsAndCounts() {
        let model = TestData.model(.populated)
        #expect(model.content == .list)
        #expect(model.allItems.count == 17)
        #expect(model.sections.map(\.section) == [.needsAttention, .waitingOnOthers, .drafts])
        #expect(model.count(for: .all) == 17)
        #expect(model.count(for: .toReview) + model.count(for: .mine) == 17)
        #expect(model.attentionCount == model.sections[0].count)
        #expect(model.showsInstanceFilter)
        #expect(!model.needsOnboarding)
    }

    @Test func roleFilterSearchAndInstanceFilter() {
        let model = TestData.model(.populated)
        model.roleFilter = .toReview
        #expect(model.filteredItems.allSatisfy { $0.mergeRequest.roles.isReviewer })
        #expect(model.sections.flatMap(\.items).count == model.count(for: .toReview))

        model.roleFilter = .all
        model.searchText = "tokenizer"
        #expect(model.filteredItems.map(\.mergeRequest.iid) == [58])
        #expect(model.count(for: .mine) == 0)
        #expect(model.count(for: .toReview) == 1)

        model.searchText = "zzz-nothing"
        #expect(model.content == .noResults(query: "zzz-nothing"))

        model.searchText = ""
        model.instanceFilter = Fixtures.secondaryInstanceID
        #expect(model.filteredItems.count == 3)
        #expect(model.allItems.count == 17)
    }

    @Test func emptyRoleFilterState() {
        let model = TestData.model(.populated)
        model.instanceFilter = Fixtures.secondaryInstanceID
        model.searchText = "plugin"
        model.roleFilter = .toReview
        #expect(model.content == .noResults(query: "plugin"))
        model.searchText = ""
        model.roleFilter = .mine
        #expect(model.content == .list)
    }

    @Test func collapsedSectionsHideFromKeyboardList() {
        let model = TestData.model(.populated)
        let total = model.visibleItems.count
        model.toggleCollapsed(.waitingOnOthers)
        #expect(model.isCollapsed(.waitingOnOthers))
        #expect(model.visibleItems.count == total - (model.sections.first { $0.section == .waitingOnOthers }?.count ?? 0))
        let first = model.visibleItem(from: nil, offset: 1)
        #expect(first?.id == model.visibleItems.first?.id)
        #expect(model.visibleItem(from: first?.id, offset: -1)?.id == first?.id)
        #expect(model.visibleItem(from: first?.id, offset: 1)?.id == model.visibleItems[1].id)
    }

    @Test func badgeModes() {
        let model = TestData.model(.populated)
        let attention = model.attentionCount
        #expect(attention > 0)
        #expect(model.badge.style == .attention)
        #expect(model.badge.count == attention)

        model.settings.badgeMode = .reviewRequestsOnly
        #expect(model.badge.count == model.reviewRequestCount)
        // !482 (unreviewed), !1290 (in progress), !77 (unapproved), !61 (nil state)
        #expect(model.reviewRequestCount == 4)

        model.settings.badgeMode = .hidden
        #expect(model.badge.count == nil)
        #expect(model.badge.style == .normal)
    }

    @Test func badgeStatesForProblems() {
        #expect(TestData.model(.onboarding).badge.style == .setup)
        #expect(TestData.model(.unreachableStale).badge.style == .offline)
        #expect(TestData.model(.unreachableStale).badge.count != nil)
        #expect(TestData.model(.tokenInvalid).badge.style == .needsToken)
        #expect(TestData.model(.multipleInstancesOneFailing).badge.style == .attention)
        #expect(TestData.model(.allClear).badge.style == .normal)
    }

    @Test func badgeMarksMatchWhatTheMenuBarDraws() {
        let setup = TestData.model(.onboarding).badge
        #expect(setup.mark == .plus)
        #expect(!setup.isDimmed)
        let token = TestData.model(.tokenInvalid).badge
        #expect(token.mark == .exclamation)
        #expect(!token.isDimmed)
        let offline = TestData.model(.unreachableNoData).badge
        #expect(offline.mark == nil)
        #expect(offline.isDimmed)
        let attention = TestData.model(.populated).badge
        #expect(attention.mark == nil && !attention.isDimmed)
        #expect(MenuBarBadge.glyphSymbolName == "arrow.triangle.merge")
    }

    @Test func contentStatesPerScenario() {
        #expect(TestData.model(.onboarding).content == .onboarding)
        #expect(TestData.model(.onboarding).needsOnboarding)
        #expect(TestData.model(.loading).content == .loading)
        #expect(TestData.model(.loading).isRefreshing)
        #expect(TestData.model(.allClear).content == .allClear)
        #expect(TestData.model(.unreachableStale).content == .list)
        #expect(TestData.model(.unreachableNoData).content == .failed(.unreachable(detail: "A server with the specified hostname could not be found.")))
        #expect(TestData.model(.tokenInvalid).content == .list)
        #expect(TestData.model(.notificationsDenied).notificationAuthorization == .denied)
        #expect(TestData.model(.notificationsDenied).content == .list)
    }

    @Test func allCaughtUpScenarioHasRowsButNothingNeedsAttention() {
        let model = TestData.model(.allCaughtUp)
        #expect(model.content == .list)
        #expect(model.attentionCount == 0)
        #expect(model.isAttentionClear)
        #expect(!model.allItems.isEmpty)
        #expect(Set(model.sections.map(\.section)) == [.waitingOnOthers, .drafts])
        #expect(model.badge.style == .normal)
    }

    @Test func emptyFilterScenarioIsReachable() {
        let model = TestData.model(.emptyFilter)
        #expect(model.roleFilter == .toReview)
        #expect(model.content == .emptyFilter(.toReview))
        #expect(model.count(for: .toReview) == 0)
        #expect(model.count(for: .mine) > 0)
        model.roleFilter = .all
        #expect(model.content == .list)
    }

    @Test func everyScenarioStarts() {
        for scenario in PreviewScenario.allCases {
            let model = TestData.model(scenario)
            #expect(model.hasLoadedInstances, "\(scenario)")
            #expect(!scenario.title.isEmpty)
        }
    }

    @Test func noticesAndStaleness() {
        let stale = TestData.model(.unreachableStale)
        let notices = stale.notices(now: TestData.now)
        #expect(notices.count == 1)
        #expect(notices[0].kind == .unreachable)
        #expect(notices[0].action == .retry)
        #expect(notices[0].dataAsOf != nil)
        #expect(stale.allItems.allSatisfy { $0.isStale })
        #expect(stale.isStale(instanceID: Fixtures.primaryInstanceID, now: TestData.now))
        #expect(stale.summary(for: Fixtures.primaryInstanceID, now: TestData.now)?.health == .offline)
        #expect(stale.status(for: Fixtures.primaryInstanceID).consecutiveFailures == 3)

        let token = TestData.model(.tokenInvalid).notices(now: TestData.now)
        #expect(token.first?.kind == .authentication)
        #expect(token.first?.action == .updateToken)

        let expiring = TestData.model(.tokenExpiringSoon).notices(now: TestData.now)
        #expect(expiring.map(\.kind) == [.tokenExpiringSoon])
        #expect(expiring.first?.title == "Token expires in 3 days")

        let multi = TestData.model(.multipleInstancesOneFailing)
        #expect(multi.notices(now: TestData.now).map(\.instanceID) == [Fixtures.secondaryInstanceID])
        #expect(multi.allItems.filter { $0.isStale }.count == 3)

        let fresh = TestData.model(.populated)
        #expect(fresh.notices(now: TestData.now).isEmpty)
        #expect(!fresh.isStale(instanceID: Fixtures.primaryInstanceID, now: TestData.now))
        #expect(fresh.isStale(instanceID: Fixtures.primaryInstanceID, now: TestData.now.addingTimeInterval(3600)))
    }

    @Test func recoveryActions() {
        let model = TestData.model(.tokenInvalid)
        #expect(model.perform(.updateToken, instanceID: Fixtures.primaryInstanceID) == .openSettingsWindow)
        let request = model.consumeSettingsRequest()
        #expect(request?.tab == .instances)
        #expect(request?.intent == .updateToken)
        #expect(request?.instanceID == Fixtures.primaryInstanceID)
        #expect(model.settingsRequest == nil)
        #expect(model.perform(.openSystemNotificationSettings) == .openSystemNotificationSettings)
    }

    @Test func backendEntryPoints() {
        let model = TestData.model(.onboarding)
        let id = TestData.instanceID
        model.setInstances([TestData.instance])
        #expect(model.content == .loading)
        model.beginRefresh(instanceID: id, at: TestData.now)
        #expect(model.status(for: id).loadState == .loading)
        #expect(model.isRefreshing)
        model.fail(instanceID: id, error: .cancelled)
        #expect(model.status(for: id).loadState == .neverLoaded)
        #expect(!model.isRefreshing)
        model.fail(instanceID: id, error: .unauthorized)
        #expect(model.content == .failed(.unauthorized))
        model.apply(InstanceSnapshot(instanceID: id, user: TestData.me, mergeRequests: [TestData.mr(pipeline: .failed)], fetchedAt: TestData.now))
        #expect(model.status(for: id).loadState == .ok)
        #expect(model.status(for: id).consecutiveFailures == 0)
        #expect(model.attentionCount == 1)
        #expect(model.lastUpdatedAt == TestData.now)
        model.setInstances([])
        #expect(model.snapshots.isEmpty)
        #expect(model.allItems.isEmpty)
        #expect(model.needsOnboarding)
    }

    @Test func disabledInstancesAreHidden() {
        let model = TestData.model(.populatedSingleInstance)
        var instance = Fixtures.primaryInstance
        instance.isEnabled = false
        model.setInstances([instance])
        #expect(model.allItems.isEmpty)
        #expect(model.content == .noEnabledInstances)
        #expect(model.summary(for: instance.id)?.health == .disabled)
    }

    @Test func settingsMutationPersistsAndNotifiesBackend() {
        let suite = "com.aarondpn.gitlab-menubar.tests.mutation"
        let spy = SpyBackend()
        let store = SettingsStore.ephemeral(suiteName: suite)
        let model = AppModel(backend: spy, settingsStore: store)
        model.settings.refreshInterval = .fiveMinutes
        model.updateSettings { $0.notifications[.pipelineFixed] = true }
        #expect(spy.settingsChanges.count == 2)
        #expect(store.loadSettings().refreshInterval == .fiveMinutes)
        #expect(store.loadSettings().notifications[.pipelineFixed])
        model.settings.refreshInterval = .fiveMinutes
        #expect(spy.settingsChanges.count == 2)
        model.applySettingsFromBackend(AppSettings(launchAtLogin: true))
        #expect(spy.settingsChanges.count == 2)
        #expect(store.loadSettings().launchAtLogin)
        model.toggleCollapsed(.drafts)
        #expect(store.loadCollapsedSections() == [.drafts])
        store.defaults?.removePersistentDomain(forName: suite)
    }

    @Test func updateInstanceForwardsOneCombinedChange() async throws {
        let spy = SpyBackend()
        let model = AppModel(backend: spy, settingsStore: .inMemory())
        var instance = Fixtures.primaryInstance
        instance.baseURL = URL(string: "https://gitlab.example.net")!
        try await model.updateInstance(instance, token: "  glpat-new \n")
        try await model.updateInstance(instance, token: "   ")
        try await model.updateInstance(instance)
        #expect(spy.updates.map(\.1) == ["glpat-new", nil, nil])
        #expect(spy.updates.allSatisfy { $0.0.baseURL == instance.baseURL })
    }

    @Test func itemResolvesURLs() {
        let model = TestData.model(.populated)
        let alexRow = model.allItems.first { $0.mergeRequest.iid == 482 }
        #expect(alexRow?.authorAvatarURL?.absoluteString == "https://gitlab.example.com/uploads/-/system/user/avatar/102/avatar.png")
        #expect(alexRow?.pipelineURL?.absoluteString == "https://gitlab.example.com/platform/api-gateway/-/pipelines/9482")
        let kaiRow = model.allItems.first { $0.mergeRequest.iid == 58 }
        #expect(kaiRow?.authorAvatarURL?.absoluteString == "https://git.example.org/gitlab/uploads/-/system/user/avatar/12/avatar.png")
        #expect(kaiRow?.pipelineURL?.absoluteString == "https://git.example.org/gitlab/oss/parser/-/pipelines/9058")
    }
}

@MainActor
final class SpyBackend: AppBackend {
    var settingsChanges: [AppSettings] = []
    func start(model: AppModel) {
        self.model = model
        model.setInstances([])
    }
    func refreshNow() async {}
    func popoverDidOpen() {}
    func validate(baseURL: URL, token: String) async throws(GitLabError) -> TokenValidation { throw .unauthorized }
    func addInstance(name: String, baseURL: URL, token: String) async throws(GitLabError) -> GitLabInstance { throw .unauthorized }
    var updates: [(GitLabInstance, String?)] = []
    func updateInstance(_ instance: GitLabInstance, token: String?) async throws(GitLabError) { updates.append((instance, token)) }
    func removeInstance(id: UUID) async {}
    func settingsDidChange(_ settings: AppSettings) { settingsChanges.append(settings) }
    /// Reported by `requestNotificationPermission` (nil: report nothing).
    var permissionResult: NotificationPermissionResult?
    var appLocation = AppInstallLocation(bundleURL: URL(filePath: "/Applications/GitLabMenubar.app"), homeDirectory: URL(filePath: "/Users/tester"))
    /// The model's `isRequestingNotificationPermission` while the backend was asked.
    var sawRequestInFlight: [Bool] = []
    /// Reported by `refreshNotificationAuthorization`.
    var currentAuthorization: NotificationAuthorization = .notDetermined
    weak var model: AppModel?
    func requestNotificationPermission() async {
        sawRequestInFlight.append(model?.isRequestingNotificationPermission ?? false)
        if let permissionResult { model?.finishNotificationPermissionRequest(permissionResult, appLocation: appLocation) }
    }
    func refreshNotificationAuthorization() async { model?.setNotificationAuthorization(currentAuthorization) }
    func sendTestNotification() async {}
}
