import Foundation

/// Injectable time source for everything that waits or timestamps (scheduler, refresh, reminders).
/// Tests use a manual clock so nothing really sleeps.
struct ServiceClock: Sendable {
    /// Current wall-clock time.
    var now: @Sendable () -> Date
    /// Suspends for a duration. Must throw `CancellationError` when the calling task is cancelled.
    var sleep: @Sendable (Duration) async throws -> Void

    /// The real clock.
    static let live = ServiceClock(
        now: { Date() },
        sleep: { duration in try await Task.sleep(for: duration) }
    )
}
