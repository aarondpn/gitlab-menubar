import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Refresh planner")
struct RefreshPlannerTests {
    let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func newInstancesAreDueImmediatelyThenEveryInterval() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a, b], now: t0)
        #expect(planner.due(now: t0) == [a, b])
        planner.recordAttempt(a, at: t0)
        #expect(planner.due(now: t0) == [b], "in flight: not due again")
        planner.recordSuccess(a, at: t0.addingTimeInterval(1))
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(61))
    }

    @Test func backoffGrowsAndIsCapped() {
        #expect(RefreshPlanner.backoffDelay(failures: 0, interval: 60) == 60)
        #expect(RefreshPlanner.backoffDelay(failures: 1, interval: 60) == 60)
        #expect(RefreshPlanner.backoffDelay(failures: 2, interval: 60) == 60)
        #expect(RefreshPlanner.backoffDelay(failures: 3, interval: 60) == 120)
        #expect(RefreshPlanner.backoffDelay(failures: 4, interval: 60) == 240)
        #expect(RefreshPlanner.backoffDelay(failures: 6, interval: 60) == 900)
        #expect(RefreshPlanner.backoffDelay(failures: 60, interval: 60) == 900)
        #expect(RefreshPlanner.backoffDelay(failures: 1, interval: 300) == 300)
    }

    @Test func failuresBackOffAndSuccessResets() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a], now: t0)
        var now = t0
        for _ in 0..<4 {
            planner.recordAttempt(a, at: now)
            planner.recordFailure(a, error: .unreachable(detail: nil), at: now)
            now = planner.entries[a]?.nextDue ?? now
        }
        #expect(planner.entries[a]?.failures == 4)
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(60 + 60 + 120 + 240))
        planner.recordSuccess(a, at: now)
        #expect(planner.entries[a]?.failures == 0)
        #expect(planner.entries[a]?.nextDue == now.addingTimeInterval(60))
    }

    @Test func retryAfterIsRespected() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a], now: t0)
        planner.recordFailure(a, error: .rateLimited(retryAfter: 600), at: t0)
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(600))
    }

    @Test func networkChangeResetsBackoff() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a], now: t0)
        for _ in 0..<5 { planner.recordFailure(a, error: .unreachable(detail: nil), at: t0) }
        let later = t0.addingTimeInterval(5)
        planner.networkChanged(now: later)
        #expect(planner.entries[a]?.failures == 0)
        #expect(planner.due(now: later) == [a])
    }

    @Test func authFailureStopsUntilTokenChanges() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a], now: t0)
        planner.recordAttempt(a, at: t0)
        planner.recordFailure(a, error: .unauthorized, at: t0)
        #expect(planner.entries[a]?.isAuthBlocked == true)
        #expect(planner.nextWake == nil)
        planner.networkChanged(now: t0.addingTimeInterval(10))
        planner.markAllDue(now: t0.addingTimeInterval(10))
        #expect(planner.due(now: t0.addingTimeInterval(10_000)).isEmpty)
        #expect(planner.staleForPopover(now: t0.addingTimeInterval(100), dataDates: [:]).isEmpty)
        planner.tokenChanged(a, now: t0.addingTimeInterval(20))
        #expect(planner.due(now: t0.addingTimeInterval(20)) == [a])
    }

    @Test func cancellationIsNotAFailure() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a], now: t0)
        planner.recordFailure(a, error: .cancelled, at: t0)
        #expect(planner.entries[a]?.failures == 0)
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(60))
    }

    @Test func popoverStaleness() {
        var planner = RefreshPlanner(interval: 300)
        planner.setInstances([a, b], now: t0)
        planner.recordAttempt(a, at: t0)
        planner.recordSuccess(a, at: t0)
        planner.recordAttempt(b, at: t0)
        planner.recordSuccess(b, at: t0)
        let dates = [a: t0, b: t0.addingTimeInterval(-100)]
        #expect(planner.staleForPopover(now: t0.addingTimeInterval(10), dataDates: dates).isEmpty, "attempted < 15 s ago")
        #expect(planner.staleForPopover(now: t0.addingTimeInterval(16), dataDates: dates) == [a, b])
        #expect(planner.staleForPopover(now: t0.addingTimeInterval(16), dataDates: [a: t0.addingTimeInterval(10), b: t0]) == [b])
    }

    @Test func intervalChangeReplansHealthyInstances() {
        var planner = RefreshPlanner(interval: 300)
        planner.setInstances([a], now: t0)
        planner.recordAttempt(a, at: t0)
        planner.recordSuccess(a, at: t0)
        planner.setInterval(30, now: t0.addingTimeInterval(10))
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(30))
        planner.setInterval(30, now: t0.addingTimeInterval(100))
        #expect(planner.entries[a]?.nextDue == t0.addingTimeInterval(100), "never in the past")
    }

    @Test func removedInstancesDisappear() {
        var planner = RefreshPlanner(interval: 60)
        planner.setInstances([a, b], now: t0)
        planner.setInstances([b], now: t0)
        #expect(planner.entries.keys.sorted { $0.uuidString < $1.uuidString } == [b])
    }
}

/// Records refresh calls; each call suspends until the test releases it.
@MainActor
final class RefreshProbe {
    var calls: [UUID] = []
    var outcomes: [UUID: RefreshOutcome] = [:]
    private var waiting: [UUID: [CheckedContinuation<Void, Never>]] = [:]
    var holds = false

    func work(_ id: UUID) async -> RefreshOutcome {
        calls.append(id)
        if holds {
            await withCheckedContinuation { waiting[id, default: []].append($0) }
        }
        return outcomes[id] ?? .success
    }

    func release(_ id: UUID) {
        for continuation in waiting.removeValue(forKey: id) ?? [] { continuation.resume() }
    }

    func count(_ id: UUID) -> Int { calls.filter { $0 == id }.count }
}

@Suite("Refresh scheduler")
@MainActor
struct RefreshSchedulerTests {
    let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!

    private func make(interval: TimeInterval = 60) -> (RefreshScheduler, TestClock, RefreshProbe) {
        let clock = TestClock()
        let probe = RefreshProbe()
        let scheduler = RefreshScheduler(interval: interval, clock: clock.serviceClock) { id in await probe.work(id) }
        return (scheduler, clock, probe)
    }

    @Test func refreshesOnStartAndThenEveryInterval() async {
        let (scheduler, clock, probe) = make()
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 && clock.pendingSleepCount == 1 })
        #expect(clock.requestedSleeps.last == 60)
        clock.advance(by: 59)
        await settle()
        #expect(probe.count(a) == 1)
        clock.advance(by: 1)
        #expect(await waitUntil { probe.count(a) == 2 })
        scheduler.stop()
    }

    @Test func overlappingRequestsAreCoalesced() async {
        let (scheduler, clock, probe) = make()
        probe.holds = true
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 })
        // A manual refresh, a popover open and a wake while the first refresh still runs.
        let manual = Task { await scheduler.refresh() }
        scheduler.popoverDidOpen(dataDates: [:])
        scheduler.systemDidWake()
        clock.advance(by: 120)
        await settle()
        #expect(probe.count(a) == 1, "joined the running refresh")
        probe.release(a)
        await manual.value
        #expect(probe.count(a) == 1)
        scheduler.stop()
    }

    @Test func instancesRefreshIndependently() async {
        let (scheduler, _, probe) = make()
        probe.holds = true
        scheduler.start(instanceIDs: [a, b])
        #expect(await waitUntil { probe.count(a) == 1 && probe.count(b) == 1 })
        probe.release(b)
        #expect(await waitUntil { scheduler.refreshingInstanceIDs == [a] }, "b finished while a is still running")
        probe.release(a)
        scheduler.stop()
    }

    @Test func failuresBackOffAndNetworkChangeResets() async {
        let (scheduler, clock, probe) = make()
        probe.outcomes[a] = .failure(.unreachable(detail: nil))
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 && clock.pendingSleepCount == 1 })
        for expected in [2, 3, 4] {
            clock.advance(by: clock.nextDeadline.map { $0.timeIntervalSince(clock.now) } ?? 0)
            #expect(await waitUntil { probe.count(a) == expected && clock.pendingSleepCount == 1 })
        }
        #expect(scheduler.plan.entries[a]?.failures == 4)
        #expect(clock.requestedSleeps.suffix(1) == [240])

        // VPN comes back: debounced network change resets back-off and refreshes right away.
        probe.outcomes[a] = .success
        scheduler.networkPathChanged()
        scheduler.networkPathChanged()
        await settle()
        clock.advance(by: 1)
        await settle()
        #expect(probe.count(a) == 4, "still debouncing")
        clock.advance(by: 1)
        #expect(await waitUntil { probe.count(a) == 5 })
        #expect(await waitUntil { scheduler.plan.entries[a]?.failures == 0 })
        scheduler.stop()
    }

    @Test func authFailureStopsAutomaticRetries() async {
        let (scheduler, clock, probe) = make()
        probe.outcomes[a] = .failure(.unauthorized)
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 && scheduler.refreshingInstanceIDs.isEmpty })
        clock.advance(by: 3600)
        scheduler.systemDidWake()
        scheduler.popoverDidOpen(dataDates: [:])
        await settle()
        #expect(probe.count(a) == 1)
        // A new token unblocks it.
        probe.outcomes[a] = .success
        scheduler.tokenChanged(a)
        #expect(await waitUntil { probe.count(a) == 2 })
        // A manual refresh is always allowed.
        probe.outcomes[a] = .failure(.unauthorized)
        await scheduler.refresh()
        await scheduler.refresh()
        #expect(probe.count(a) == 4)
        scheduler.stop()
    }

    @Test func popoverOpenRefreshesOnlyStaleData() async {
        let (scheduler, clock, probe) = make(interval: 300)
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 && scheduler.refreshingInstanceIDs.isEmpty })
        clock.advance(by: 10)
        scheduler.popoverDidOpen(dataDates: [a: clock.now.addingTimeInterval(-10)])
        await settle()
        #expect(probe.count(a) == 1, "fresh data")
        clock.advance(by: 10)
        scheduler.popoverDidOpen(dataDates: [a: clock.now.addingTimeInterval(-20)])
        #expect(await waitUntil { probe.count(a) == 2 })
        scheduler.stop()
    }

    @Test func removingAnInstanceStopsIt() async {
        let (scheduler, clock, probe) = make()
        probe.holds = true
        scheduler.start(instanceIDs: [a, b])
        #expect(await waitUntil { probe.count(a) == 1 && probe.count(b) == 1 })
        scheduler.setInstances([b])
        #expect(!scheduler.refreshingInstanceIDs.contains(a))
        probe.release(a)
        probe.release(b)
        await settle()
        clock.advance(by: 600)
        #expect(await waitUntil { probe.count(b) >= 2 })
        #expect(probe.count(a) == 1)
        scheduler.stop()
        #expect(scheduler.refreshingInstanceIDs.isEmpty)
    }

    @Test func intervalChangeTakesEffect() async {
        let (scheduler, clock, probe) = make(interval: 300)
        scheduler.start(instanceIDs: [a])
        #expect(await waitUntil { probe.count(a) == 1 && clock.pendingSleepCount == 1 })
        scheduler.setInterval(30)
        await settle()
        clock.advance(by: 30)
        #expect(await waitUntil { probe.count(a) == 2 })
        scheduler.stop()
    }
}
