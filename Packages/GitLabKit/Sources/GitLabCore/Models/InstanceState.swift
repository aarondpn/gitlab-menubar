import Foundation

/// Everything fetched for one instance in one successful refresh.
public struct InstanceSnapshot: Codable, Hashable, Sendable {
    public var instanceID: UUID
    /// The token owner ("me" for attention classification).
    public var user: GitLabUser
    /// Deduplicated merge requests (one entry per MR, roles merged).
    public var mergeRequests: [MergeRequest]
    /// When the data was fetched.
    public var fetchedAt: Date
    /// `metadata { version }`, when known.
    public var gitLabVersion: String?

    public init(instanceID: UUID, user: GitLabUser, mergeRequests: [MergeRequest], fetchedAt: Date, gitLabVersion: String? = nil) {
        self.instanceID = instanceID
        self.user = user
        self.mergeRequests = mergeRequests
        self.fetchedAt = fetchedAt
        self.gitLabVersion = gitLabVersion
    }
}

/// Load phase of one instance.
public enum InstanceLoadState: Hashable, Sendable {
    /// No fetch attempted yet in this launch.
    case neverLoaded
    /// First fetch in progress (no successful fetch yet in this launch).
    case loading
    /// The last fetch succeeded.
    case ok
    /// The last fetch failed. Previously fetched data may still be shown (stale).
    case failed(GitLabError)
}

/// Per-instance status, maintained by the backend through `AppModel` mutation entry points.
public struct InstanceStatus: Hashable, Sendable {
    public var loadState: InstanceLoadState
    /// A request is in flight right now (first load or background refresh).
    public var isRefreshing: Bool
    public var lastAttemptAt: Date?
    public var lastSuccessAt: Date?
    /// Failures in a row (for back-off and messaging). Reset on success.
    public var consecutiveFailures: Int

    public init(loadState: InstanceLoadState = .neverLoaded, isRefreshing: Bool = false, lastAttemptAt: Date? = nil, lastSuccessAt: Date? = nil, consecutiveFailures: Int = 0) {
        self.loadState = loadState
        self.isRefreshing = isRefreshing
        self.lastAttemptAt = lastAttemptAt
        self.lastSuccessAt = lastSuccessAt
        self.consecutiveFailures = consecutiveFailures
    }

    /// Initial status of an instance.
    public static let initial = InstanceStatus()

    /// The error of the last fetch, if it failed.
    public var error: GitLabError? {
        if case .failed(let error) = loadState { return error }
        return nil
    }
}

/// Coarse per-instance health, e.g. for a status dot in Settings or the instance filter.
public enum InstanceHealth: String, Hashable, Sendable {
    case disabled
    /// Never loaded or first load running.
    case loading
    case ok
    /// Data is older than expected but the last fetch did not fail.
    case stale
    /// Unreachable / TLS — typically VPN down.
    case offline
    /// Token rejected, missing scope, or unavailable from the Keychain.
    case authProblem
    /// Any other failure.
    case error
}

/// System notification permission as last reported by the backend.
public enum NotificationAuthorization: String, Codable, Hashable, Sendable {
    case notDetermined, denied, authorized, provisional

    /// Notifications can be delivered.
    public var canDeliver: Bool { self == .authorized || self == .provisional }

    /// User-facing description for Settings.
    public var title: String {
        switch self {
        case .notDetermined: "Not requested yet"
        case .denied: "Turned off in System Settings"
        case .authorized: "Allowed"
        case .provisional: "Delivered quietly"
        }
    }
}
