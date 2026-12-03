import Foundation
import GitLabCore

/// When each instance should refresh next. A pure value type (all decisions, no timers), so the
/// rules are unit-tested without waiting; `RefreshScheduler` drives it.
///
/// - Healthy instances refresh every `interval` after their last attempt finished.
/// - Failing instances back off exponentially (30 s doubling, never below the interval, capped at
///   15 min); a `Retry-After` from GitLab is respected. Success or a network path change resets it.
/// - Authentication failures (rejected token, missing scope, Keychain denied) and unusable base
///   URLs stop automatic refreshes for that instance until it is edited (new token or base URL)
///   or the user refreshes manually.
struct RefreshPlanner: Sendable {
    struct Entry: Hashable, Sendable {
        /// Next automatic refresh; nil while in flight or blocked.
        var nextDue: Date?
        var lastAttempt: Date?
        var lastSuccess: Date?
        var failures = 0
        var isAuthBlocked = false
    }

    static let backoffBase: TimeInterval = 30
    static let backoffCap: TimeInterval = 15 * 60
    /// Popover opening refreshes data older than this.
    static let popoverStaleness: TimeInterval = 15

    private(set) var interval: TimeInterval
    private(set) var entries: [UUID: Entry] = [:]

    init(interval: TimeInterval) {
        self.interval = interval
    }

    // MARK: Instances

    /// Adds new instances (due immediately) and drops missing ones.
    mutating func setInstances(_ ids: Set<UUID>, now: Date) {
        entries = entries.filter { ids.contains($0.key) }
        for id in ids where entries[id] == nil {
            entries[id] = Entry(nextDue: now)
        }
    }

    mutating func remove(_ id: UUID) {
        entries[id] = nil
    }

    // MARK: Outcomes

    /// A refresh started: no automatic refresh until it finished.
    mutating func recordAttempt(_ id: UUID, at date: Date) {
        entries[id]?.lastAttempt = date
        entries[id]?.nextDue = nil
    }

    mutating func recordSuccess(_ id: UUID, at date: Date) {
        guard var entry = entries[id] else { return }
        entry.failures = 0
        entry.isAuthBlocked = false
        entry.lastSuccess = date
        entry.nextDue = date.addingTimeInterval(interval)
        entries[id] = entry
    }

    mutating func recordFailure(_ id: UUID, error: GitLabError, at date: Date) {
        guard var entry = entries[id] else { return }
        if error == .cancelled {
            entry.nextDue = entry.isAuthBlocked ? nil : date.addingTimeInterval(interval)
            entries[id] = entry
            return
        }
        entry.failures += 1
        if error.isAuthenticationProblem || error.isConfigurationProblem {
            entry.isAuthBlocked = true
            entry.nextDue = nil
        } else {
            var delay = Self.backoffDelay(failures: entry.failures, interval: interval)
            if case .rateLimited(let retryAfter?) = error { delay = max(delay, min(retryAfter, 3600)) }
            entry.nextDue = date.addingTimeInterval(delay)
        }
        entries[id] = entry
    }

    /// The refresh did not run (instance gone, result discarded): try again after the interval.
    mutating func recordSkipped(_ id: UUID, at date: Date) {
        guard var entry = entries[id] else { return }
        entry.nextDue = entry.isAuthBlocked ? nil : date.addingTimeInterval(interval)
        entries[id] = entry
    }

    /// Delay before the next attempt after `failures` consecutive failures.
    static func backoffDelay(failures: Int, interval: TimeInterval) -> TimeInterval {
        guard failures > 0 else { return interval }
        let exponential = backoffBase * pow(2, Double(min(failures - 1, 20)))
        return min(max(interval, exponential), max(backoffCap, interval))
    }

    // MARK: Triggers

    /// Network path changed (VPN up/down): reset back-off, refresh every unblocked instance now.
    mutating func networkChanged(now: Date) {
        for id in entries.keys where entries[id]?.isAuthBlocked == false {
            entries[id]?.failures = 0
            if entries[id]?.nextDue != nil { entries[id]?.nextDue = now }
        }
    }

    /// Woke from sleep: refresh every unblocked, idle instance now (back-off is kept).
    mutating func markAllDue(now: Date) {
        for id in entries.keys where entries[id]?.isAuthBlocked == false && entries[id]?.nextDue != nil {
            entries[id]?.nextDue = now
        }
    }

    /// A new token was saved: unblock and refresh now.
    mutating func tokenChanged(_ id: UUID, now: Date) {
        guard entries[id] != nil else { return }
        entries[id]?.isAuthBlocked = false
        entries[id]?.failures = 0
        entries[id]?.nextDue = now
    }

    /// The poll interval changed: re-plan healthy, idle instances from their last success.
    mutating func setInterval(_ newInterval: TimeInterval, now: Date) {
        interval = newInterval
        for (id, entry) in entries where entry.nextDue != nil && entry.failures == 0 && !entry.isAuthBlocked {
            let base = entry.lastSuccess ?? entry.lastAttempt ?? now
            entries[id]?.nextDue = max(now, base.addingTimeInterval(newInterval))
        }
    }

    // MARK: Queries

    /// Instances whose automatic refresh is due.
    func due(now: Date) -> [UUID] {
        entries.compactMap { id, entry in
            guard let next = entry.nextDue, next <= now else { return nil }
            return id
        }.sorted { $0.uuidString < $1.uuidString }
    }

    /// The earliest future refresh, if any.
    var nextWake: Date? {
        entries.values.compactMap(\.nextDue).min()
    }

    /// Instances to refresh because the popover opened: data older than 15 s (or none), no attempt
    /// in the last 15 s, not blocked by an authentication failure.
    func staleForPopover(now: Date, dataDates: [UUID: Date]) -> [UUID] {
        entries.compactMap { id, entry in
            guard !entry.isAuthBlocked else { return nil }
            if let attempt = entry.lastAttempt, now.timeIntervalSince(attempt) < Self.popoverStaleness { return nil }
            if let date = dataDates[id], now.timeIntervalSince(date) <= Self.popoverStaleness { return nil }
            return id
        }.sorted { $0.uuidString < $1.uuidString }
    }
}
