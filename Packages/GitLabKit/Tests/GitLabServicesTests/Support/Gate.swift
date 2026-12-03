import Foundation

/// Holds async work until a test opens it, keyed by name. Lets a test freeze a request "in flight"
/// and change the world meanwhile.
actor Gate {
    private var opened: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    /// Suspends until `key` is opened (returns at once if it already is).
    func wait(_ key: String) async {
        if opened.contains(key) { return }
        await withCheckedContinuation { waiters[key, default: []].append($0) }
    }

    func open(_ key: String) {
        opened.insert(key)
        for waiter in waiters.removeValue(forKey: key) ?? [] { waiter.resume() }
    }

    /// Number of callers currently held at `key`.
    func waiting(_ key: String) -> Int { waiters[key]?.count ?? 0 }
}
