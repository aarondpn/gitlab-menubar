import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

/// Waits (briefly) until an async condition holds.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<3000 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}

@Suite("Baseline, incomplete fetches and notification edge cases")
struct BaselineTests {
    typealias D = TestData
    let allOn: NotificationSettings = {
        var settings = NotificationSettings()
        for kind in MergeRequestEvent.Kind.allCases { settings[kind] = true }
        return settings
    }()

    @Test func partialMergeRequestsProduceNoEvents() {
        let old = D.snapshot([D.mr(1, pipeline: .running), D.mr(2, pipeline: .running)])
        let new = D.snapshot([D.mr(1, pipeline: .failed), D.mr(2, pipeline: .failed)])
        let events = SnapshotDiffer.events(old: old, new: new, instance: D.instance, settings: allOn, now: D.now,
                                           skipping: [D.mr(1).id])
        #expect(events.map(\.mergeRequest?.id) == [D.mr(2).id])
    }

    @Test func baselineKeepsPreviousEntriesForPartialData() {
        let previous = D.snapshot([D.mr(1, pipeline: .failed)])
        // MR 1 came back with a null pipeline (resolver error); MR 3 is new but partial.
        let current = D.snapshot([D.mr(1, pipeline: nil), D.mr(3)])
        let baseline = SnapshotDiffer.baseline(previous: previous, current: current, partialIDs: [D.mr(1).id, D.mr(3).id], carried: [])
        #expect(baseline.mergeRequests.map(\.id) == [D.mr(1).id])
        #expect(baseline.mergeRequests.first?.pipeline?.status == .failed)
        // The next complete fetch compares against the kept entry: no "Pipeline failed" again,
        // and MR 3 counts as new (its events were skipped while partial).
        let next = D.snapshot([D.mr(1, pipeline: .failed), D.mr(3, roles: .reviewer, author: D.alex,
                                                                      reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])])
        let kinds = SnapshotDiffer.events(old: baseline, new: next, instance: D.instance, settings: allOn, now: D.now).map(\.kind)
        #expect(kinds == [.reviewRequested])
        // A first fetch is a baseline anyway: nothing is dropped.
        #expect(SnapshotDiffer.baseline(previous: nil, current: current, partialIDs: [D.mr(3).id], carried: []) == current)
    }

    @Test func transientMergeStatusKeepsTheSettledOneInTheBaseline() {
        let settled = D.snapshot([D.mr(1, mergeStatus: .notApproved)])
        let checking = D.snapshot([D.mr(1, mergeStatus: .checking)])
        let baseline = SnapshotDiffer.baseline(previous: settled, current: checking, partialIDs: [], carried: [])
        #expect(baseline.mergeRequests.first?.mergeStatus == .notApproved)
        // NOT_APPROVED -> (CHECKING) -> MERGEABLE still says "Ready to merge".
        let mergeable = D.snapshot([D.mr(1, mergeStatus: .mergeable)])
        #expect(SnapshotDiffer.events(old: baseline, new: mergeable, instance: D.instance, settings: allOn, now: D.now).map(\.kind) == [.readyToMerge])

        // REQUESTED_CHANGES -> (UNCHECKED blip) -> REQUESTED_CHANGES: no second "Changes requested".
        let noStates = [Reviewer(user: D.alex)]
        let requested = D.snapshot([D.mr(2, reviewers: noStates, mergeStatus: .requestedChanges)])
        let blip = D.snapshot([D.mr(2, reviewers: noStates, mergeStatus: .unchecked)])
        let kept = SnapshotDiffer.baseline(previous: requested, current: blip, partialIDs: [], carried: [])
        #expect(SnapshotDiffer.events(old: kept, new: requested, instance: D.instance, settings: allOn, now: D.now).isEmpty)
    }

    @Test func disappearancePlanNeverGuessesFromIncompleteLists() {
        let mine = D.mr(1, roles: .author)
        let review = D.mr(2, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        let old = D.snapshot([mine, review])
        let new = D.snapshot([])

        var incomplete = FetchCompleteness()
        incomplete.incompleteLists = [.authored, .reviewRequested]
        let carried = SnapshotDiffer.disappearancePlan(old: old, new: new, completeness: incomplete, looksUpMergedOrClosed: true)
        #expect(carried.lookup.isEmpty, "a truncated or broken list must not produce merged/closed lookups")
        #expect(carried.carry.map(\.id) == [mine.id, review.id])

        let complete = SnapshotDiffer.disappearancePlan(old: old, new: new, completeness: FetchCompleteness(), looksUpMergedOrClosed: true)
        #expect(complete.lookup.map(\.id) == [mine.id])
        #expect(complete.carry.isEmpty)

        var paged = FetchCompleteness()
        paged.pagedLists = [.reviewRequested, .authored]
        let shifted = SnapshotDiffer.disappearancePlan(old: old, new: new, completeness: paged, looksUpMergedOrClosed: false)
        #expect(shifted.lookup.isEmpty)
        #expect(shifted.carry.map(\.id) == [mine.id, review.id], "may have shifted between pages")
    }

    @Test func carriedEntriesExpire() {
        let mr = D.mr(1)
        let fresh = LiveBackend.carriedSince([mr], previous: nil, now: D.now)
        #expect(fresh[mr.id] == D.now)
        let kept = LiveBackend.carriedSince([mr], previous: fresh, now: D.now.addingTimeInterval(3600))
        #expect(kept[mr.id] == D.now)
        #expect(LiveBackend.carriedSince([mr], previous: fresh, now: D.now.addingTimeInterval(SnapshotDiffer.carryLimit + 1)).isEmpty)
    }

    @Test func autoMergeCompletedByMyAutoMergeNotifies() {
        let settings = NotificationSettings()
        let autoMerge = D.mr(1, autoMerge: true)
        let lookups = [autoMerge.id: MergeRequestStateLookup(id: autoMerge.id, state: .merged, mergeUser: D.me)]
        let events = SnapshotDiffer.mergedOrClosedEvents(candidates: [autoMerge], lookups: lookups, me: D.me, instance: D.instance,
                                                         settings: settings, now: D.now)
        #expect(events.map(\.title) == ["Merged"])
        // Merged by hand by me: still quiet.
        let manual = D.mr(2)
        let manualLookup = [manual.id: MergeRequestStateLookup(id: manual.id, state: .merged, mergeUser: D.me)]
        #expect(SnapshotDiffer.mergedOrClosedEvents(candidates: [manual], lookups: manualLookup, me: D.me, instance: D.instance,
                                                    settings: settings, now: D.now).isEmpty)
    }

    @Test func tokenReminderIsNeverFoldedIntoTheSummary() {
        let events = (1...4).map { MergeRequestEvent.pipelineFailed(D.mr($0), instance: D.instance, at: D.now) }
            + [.tokenExpiringSoon(instance: D.instance, expiresAt: D.now.addingTimeInterval(2 * 86_400), now: D.now)]
        let contents = NotificationComposer.contents(for: events, instance: D.instance, playSound: true, now: D.now)
        #expect(contents.count == 5, "4 MR events stay individual; the reminder doesn't push them into a summary")
        #expect(contents.last?.url == D.instance.createTokenURL)

        let many = (1...6).map { MergeRequestEvent.pipelineFailed(D.mr($0), instance: D.instance, at: D.now) }
            + [.tokenExpiringSoon(instance: D.instance, expiresAt: D.now.addingTimeInterval(2 * 86_400), now: D.now)]
        let collapsed = NotificationComposer.contents(for: many, instance: D.instance, playSound: true, now: D.now)
        #expect(collapsed.count == 2)
        #expect(collapsed.first?.title == "6 updates on 6 merge requests")
        #expect(collapsed.last?.title.hasPrefix("Access token expires") == true)
        #expect(collapsed.last?.url == D.instance.createTokenURL)
    }

    @Test func composedNotificationURLsPassTheLinkPolicy() {
        var hostile = D.mr(1)
        hostile.webURL = URL(string: "https://evil.example.net/phish")!
        var script = D.mr(2)
        script.webURL = URL(string: "javascript:alert(1)")!
        let events = [MergeRequestEvent.pipelineFailed(hostile, instance: D.instance, at: D.now),
                      .pipelineFailed(script, instance: D.instance, at: D.now),
                      .pipelineFailed(D.mr(3), instance: D.instance, at: D.now)]
        let urls = NotificationComposer.contents(for: events, instance: D.instance, playSound: true, now: D.now).map(\.url)
        #expect(urls == [nil, nil, D.mr(3).webURL])
    }

    // MARK: Client completeness

    @Test func clientReportsMissingAndPartialNodes() async throws {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = [FakeMR(id: 1), FakeMR(id: 2), FakeMR(id: 3)]
            $0.nullNodes = [2]
            $0.partialNodes = [3]
        }
        let client = GitLabClient(baseURL: D.baseURL, token: "t", transport: server.transport)
        let fetched = try await client.fetchMergeRequests()
        #expect(fetched.lists[.authored]?.count == 2)
        #expect(fetched.completeness.incompleteLists == [.authored], "a null node means a missing MR")
        #expect(fetched.completeness.partialIDs == ["gid://gitlab/MergeRequest/3"])
        #expect(fetched.completeness.pagedLists.isEmpty)
    }

    @Test func truncatedAndPagedListsAreMarked() async throws {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = (1...(GraphQLQueries.maxMergeRequestsPerList + 5)).map { FakeMR(id: $0) }
            $0.lists[.reviewRequested] = (1...(GraphQLQueries.pageSize + 1)).map { FakeMR(id: 1000 + $0) }
        }
        let client = GitLabClient(baseURL: D.baseURL, token: "t", transport: server.transport)
        let fetched = try await client.fetchMergeRequests()
        #expect(fetched.truncatedLists == [.authored])
        #expect(fetched.completeness.incompleteLists == [.authored])
        #expect(fetched.completeness.pagedLists == [.authored, .reviewRequested])
    }

    @Test func unmappableNodeMarksTheListIncomplete() {
        var dto = MergeRequestDTO()
        dto.id = nil
        let fetched = FetchedMergeRequests(user: UserDTO(id: "gid://gitlab/User/1", username: "sam.rivera"), gitLabVersion: nil,
                                           lists: [.assigned: [dto]])
        let mapped = MergeRequestMapper.mapped(from: fetched, instance: D.instance, fetchedAt: D.now)
        #expect(mapped?.snapshot.mergeRequests.isEmpty == true)
        #expect(mapped?.completeness.incompleteLists == [.assigned])
    }

    // MARK: Transport, Keychain, network

    @Test func responseBodiesAreCapped() async throws {
        func stream(_ count: Int) -> AsyncStream<UInt8> {
            AsyncStream { continuation in
                for _ in 0..<count { continuation.yield(0x20) }
                continuation.finish()
            }
        }
        #expect(try await ResponseLimit.collect(stream(10), expectedLength: 10, limit: 10).count == 10)
        await #expect(throws: GitLabError.self) { try await ResponseLimit.collect(stream(11), expectedLength: -1, limit: 10) }
        await #expect(throws: GitLabError.self) { try await ResponseLimit.collect(stream(0), expectedLength: 1_000_000, limit: 10) }
    }

    @Test func lockedKeychainIsRetriedButDenialIsRemembered() async throws {
        let id = UUID()
        let statuses = StatusSequence([errSecInteractionNotAllowed, errSecSuccess])
        let store = KeychainTokenStore(service: "test", copyMatching: { _ in
            let status = statuses.next()
            return (status, status == errSecSuccess ? Data("glpat-x".utf8) : nil)
        })
        await #expect(throws: GitLabError.keychainLocked) { try await store.token(for: id) }
        #expect(try await store.token(for: id) == "glpat-x", "locked is not cached as a failure")
        #expect(statuses.calls == 2)

        let denied = StatusSequence([errSecAuthFailed, errSecSuccess])
        let deniedStore = KeychainTokenStore(service: "test", copyMatching: { _ in (denied.next(), nil) })
        await #expect(throws: GitLabError.tokenUnavailable) { try await deniedStore.token(for: id) }
        await #expect(throws: GitLabError.tokenUnavailable) { try await deniedStore.token(for: id) }
        #expect(denied.calls == 1, "a denied prompt is not repeated by polling")

        #expect(GitLabError.keychainLocked.isTransient)
        #expect(!GitLabError.keychainLocked.isAuthenticationProblem)
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([id], now: D.now)
        planner.recordFailure(id, error: .keychainLocked, at: D.now)
        #expect(planner.entries[id]?.isAuthBlocked == false)
        #expect(planner.entries[id]?.nextDue != nil)
    }

    @Test func networkSignatureIgnoresInterfaceNameChurn() {
        let wifi = SystemEventMonitor.signature(status: "satisfied", interfaceTypes: ["wifi"])
        // Another short-lived utun next to an existing one: same types, same signature.
        #expect(SystemEventMonitor.signature(status: "satisfied", interfaceTypes: ["other", "wifi"])
                == SystemEventMonitor.signature(status: "satisfied", interfaceTypes: ["other", "other", "wifi"]))
        // A VPN coming up (other interface preferred), or losing the network, is a change.
        #expect(SystemEventMonitor.signature(status: "satisfied", interfaceTypes: ["other", "wifi"]) != wifi)
        #expect(SystemEventMonitor.signature(status: "satisfied", interfaceTypes: ["wifi", "other"]) != wifi)
        #expect(SystemEventMonitor.signature(status: "unsatisfied", interfaceTypes: []) != wifi)
    }
}

/// Hands out scripted Keychain statuses (last one repeats) and counts calls.
final class StatusSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [OSStatus]
    private(set) var calls = 0

    init(_ statuses: [OSStatus]) { self.statuses = statuses }

    func next() -> OSStatus {
        lock.withLock {
            calls += 1
            return statuses.count > 1 ? statuses.removeFirst() : statuses[0]
        }
    }
}

@Suite("LiveBackend: incomplete data and races")
@MainActor
struct LiveBackendRaceTests {
    typealias D = TestData
    let instance = TestData.instance

    private func server() -> FakeGitLabServer {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = [FakeMR(id: 1, reviewers: [.init(user: .alex, state: "UNREVIEWED")], pipelineStatus: "FAILED")]
            $0.lists[.reviewRequested] = [FakeMR(id: 2, author: .alex, reviewers: [.init(user: .me, state: "UNREVIEWED")])]
        }
        return server
    }

    @Test func aNullNodeDoesNotRenotifyWhenItComesBack() async throws {
        let server = server()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())

        server.update { $0.nullNodes = [2] }
        await harness.model.refresh()
        #expect(harness.status().loadState == .ok)
        #expect(harness.model.snapshots[instance.id]?.mergeRequests.count == 1, "the UI shows what came back")
        server.update { $0.nullNodes = [] }
        await harness.model.refresh()
        #expect(harness.notifications.posted.isEmpty, "\(harness.notifications.posted.map(\.title))")
        #expect(server.count("lookup") == 0)
        harness.stop()
    }

    @Test func aPartialNodeDoesNotRenotify() async throws {
        let server = server()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())

        server.update { $0.partialNodes = [1] }
        await harness.model.refresh()
        #expect(harness.model.snapshots[instance.id]?.mergeRequests.first { $0.iid == 1 }?.pipeline == nil)
        server.update { $0.partialNodes = [] }
        await harness.model.refresh()
        #expect(harness.notifications.posted.isEmpty, "\(harness.notifications.posted.map(\.title))")
        harness.stop()
    }

    @Test func reEnablingStartsFromAFreshBaseline() async throws {
        let server = server()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server)
        harness.model.start()
        #expect(await harness.waitForLoad())
        try await harness.model.setInstanceEnabled(instance.id, false)
        // While paused: MR 1 merged by someone else, a new review request, a pipeline fixed.
        server.update {
            $0.lists[.authored] = []
            $0.lookups["gid://gitlab/MergeRequest/1"] = ("merged", .alex)
            $0.lists[.reviewRequested]?.append(FakeMR(id: 3, author: .mia, reviewers: [.init(user: .me, state: "UNREVIEWED")]))
        }
        try await harness.model.setInstanceEnabled(instance.id, true)
        #expect(await waitUntil { harness.status().loadState == .ok && !harness.status().isRefreshing
            && harness.model.snapshots[instance.id]?.mergeRequests.count == 2 })
        await settle()
        #expect(harness.notifications.posted.isEmpty, "\(harness.notifications.posted.map(\.title))")
        #expect(server.count("lookup") == 0)
        harness.stop()
    }

    @Test func tokenChangeDuringMetadataReadIsNotOverwritten() async throws {
        let gate = Gate()
        let server = server()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server, intercept: { request in
            guard request.url?.path().hasSuffix("personal_access_tokens/self") == true,
                  request.value(forHTTPHeaderField: "Authorization") == "Bearer t" else { return nil }
            await gate.wait("old-metadata")
            return (Data(#"{"scopes":["read_api"],"expires_at":"2026-12-24"}"#.utf8), HTTPURLResponse.make(request, status: 200))
        })
        harness.model.start()
        #expect(await eventually { await gate.waiting("old-metadata") == 1 })

        try await harness.model.updateInstance(instance, token: "glpat-new")
        let fresh = DateParsing.day("2027-06-30")
        #expect(harness.model.tokenExpiries[instance.id]?.expiresAt == fresh)
        await gate.open("old-metadata")
        #expect(await harness.waitForLoad())
        await settle()
        #expect(harness.model.tokenExpiries[instance.id]?.expiresAt == fresh, "the old token's expiry must not come back")
        #expect(harness.cache.record(for: instance.id)?.tokenExpiry?.expiresAt == fresh)
        harness.stop()
    }

    @Test func aSupersededRefreshDoesNotClearTheNewOnesSpinner() async throws {
        let gate = Gate()
        let server = server()
        let harness = BackendHarness(instances: [instance], tokens: [instance.id: "t"], server: server, intercept: { request in
            guard request.graphQLQuery?.contains("authoredMergeRequests(") == true else { return nil }
            switch request.value(forHTTPHeaderField: "Authorization") {
            case "Bearer t"?: await gate.wait("old")
            case "Bearer glpat-new"?: await gate.wait("new")
            default: break
            }
            return nil
        })
        harness.model.start()
        let heldOld = await eventually { await gate.waiting("old") == 1 }
        #expect(heldOld)
        try await harness.model.updateInstance(instance, token: "glpat-new")
        let heldNew = await eventually { await gate.waiting("new") == 1 }
        #expect(heldNew)
        #expect(harness.status().isRefreshing)

        await gate.open("old")
        await settle()
        #expect(harness.status().isRefreshing, "the replacement refresh is still running")
        #expect(harness.status().loadState != .neverLoaded)

        await gate.open("new")
        #expect(await harness.waitForLoad())
        #expect(harness.status().loadState == .ok)
        harness.stop()
    }
}
