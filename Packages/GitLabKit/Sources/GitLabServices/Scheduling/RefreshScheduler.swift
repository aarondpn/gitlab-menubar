import Foundation
import GitLabCore

/// Result of one instance refresh, reported back to the scheduler.
enum RefreshOutcome: Hashable, Sendable {
    case success
    case failure(GitLabError)
    /// Nothing happened (instance gone, result discarded after a token/base URL change).
    case skipped
}

/// Drives `RefreshPlanner`: one timer for the earliest due instance, plus wake, network and
/// popover triggers. Runs on the main actor; the refresh work it starts awaits the network off
/// the main actor.
///
/// - Instances refresh independently and concurrently: each has at most one refresh in flight.
///   A request for an instance that is already refreshing joins the running refresh (coalescing),
///   so refreshes never overlap and a slow or failing instance never delays another.
/// - Time is injected (`ServiceClock`): tests advance a manual clock instead of sleeping.
@MainActor
final class RefreshScheduler {
    typealias Work = @MainActor (UUID) async -> RefreshOutcome

    /// Network path changes come in bursts (VPN up/down); act once they settle.
    static let networkDebounce: Duration = .seconds(2)

    private var planner: RefreshPlanner
    private let clock: ServiceClock
    private let work: Work
    private var inFlight: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    private var timer: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private(set) var isRunning = false

    init(interval: TimeInterval, clock: ServiceClock, work: @escaping Work) {
        planner = RefreshPlanner(interval: interval)
        self.clock = clock
        self.work = work
    }

    /// Read-only view for tests and diagnostics.
    var plan: RefreshPlanner { planner }

    /// Instances with a refresh in flight.
    var refreshingInstanceIDs: Set<UUID> { Set(inFlight.keys) }

    // MARK: Lifecycle

    /// Starts automatic refreshing for `instanceIDs` (each is refreshed right away).
    func start(instanceIDs: Set<UUID>) {
        isRunning = true
        planner.setInstances(instanceIDs, now: clock.now())
        reschedule()
    }

    /// Stops everything and cancels running refreshes.
    func stop() {
        isRunning = false
        timer?.cancel()
        timer = nil
        debounce?.cancel()
        debounce = nil
        for id in Array(inFlight.keys) { cancel(id) }
    }

    /// The set of enabled instances changed. New ones refresh right away; removed or disabled ones
    /// stop (their running refresh is cancelled).
    func setInstances(_ ids: Set<UUID>) {
        for id in inFlight.keys where !ids.contains(id) { cancel(id) }
        planner.setInstances(ids, now: clock.now())
        reschedule()
    }

    func setInterval(_ interval: TimeInterval) {
        guard interval != planner.interval else { return }
        planner.setInterval(interval, now: clock.now())
        reschedule()
    }

    // MARK: Triggers

    /// Refreshes `ids` (default: all instances, including auth-blocked ones: the user asked) and
    /// waits until they finished. Joins refreshes that are already running.
    func refresh(_ ids: [UUID]? = nil) async {
        let targets = ids ?? planner.entries.keys.sorted { $0.uuidString < $1.uuidString }
        let tasks = targets.filter { planner.entries[$0] != nil }.map { launch($0) }
        reschedule()
        for task in tasks { await task.value }
    }

    /// A new token was saved for `id`: unblock it and refresh with the new token. A refresh that
    /// still uses the old token is cancelled rather than joined.
    func tokenChanged(_ id: UUID) {
        cancel(id)
        planner.tokenChanged(id, now: clock.now())
        reschedule()
    }

    /// The popover opened: refresh instances whose data is older than 15 s.
    func popoverDidOpen(dataDates: [UUID: Date]) {
        let stale = planner.staleForPopover(now: clock.now(), dataDates: dataDates).filter { inFlight[$0] == nil }
        guard !stale.isEmpty else { return }
        for id in stale { launch(id) }
        reschedule()
    }

    /// The Mac woke up: refresh now.
    func systemDidWake() {
        planner.markAllDue(now: clock.now())
        reschedule()
    }

    /// A network path changed: after the burst settles, reset back-off and refresh now.
    func networkPathChanged() {
        debounce?.cancel()
        let clock = clock
        debounce = Task { [weak self] in
            do { try await clock.sleep(Self.networkDebounce) } catch { return }
            guard let self, self.isRunning else { return }
            self.planner.networkChanged(now: clock.now())
            self.reschedule()
        }
    }

    // MARK: Internals

    /// Starts a refresh of `id` unless one is running; returns the (new or running) task.
    @discardableResult
    private func launch(_ id: UUID) -> Task<Void, Never> {
        if let running = inFlight[id] { return running.task }
        planner.recordAttempt(id, at: clock.now())
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            let outcome = await self.work(id)
            self.finish(id, token: token, outcome: outcome)
        }
        inFlight[id] = (token, task)
        return task
    }

    private func finish(_ id: UUID, token: UUID, outcome: RefreshOutcome) {
        guard inFlight[id]?.token == token else { return }
        inFlight[id] = nil
        let now = clock.now()
        switch outcome {
        case .success: planner.recordSuccess(id, at: now)
        case .failure(let error): planner.recordFailure(id, error: error, at: now)
        case .skipped: planner.recordSkipped(id, at: now)
        }
        reschedule()
    }

    private func cancel(_ id: UUID) {
        guard let running = inFlight.removeValue(forKey: id) else { return }
        running.task.cancel()
        planner.recordSkipped(id, at: clock.now())
    }

    /// Launches everything that is due and arms the timer for the next due date.
    private func reschedule() {
        timer?.cancel()
        timer = nil
        guard isRunning else { return }
        let now = clock.now()
        for id in planner.due(now: now) where inFlight[id] == nil { launch(id) }
        guard let wake = planner.nextWake else { return }
        let delay = max(0, wake.timeIntervalSince(now))
        let clock = clock
        timer = Task { [weak self] in
            do { try await clock.sleep(.milliseconds(Int((delay * 1000).rounded(.up)))) } catch { return }
            self?.reschedule()
        }
    }
}
