import Foundation

/// Result of validating a base URL + token pair (shown live in the "Add instance" sheet).
public struct TokenValidation: Codable, Hashable, Sendable {
    /// The scope the app needs.
    public static let requiredScope = "read_api"
    /// Scopes that include read access to the API.
    public static let sufficientScopes: Set<String> = ["read_api", "api"]

    /// The token owner.
    public var user: GitLabUser
    /// `metadata { version }`, e.g. "17.9.1".
    public var gitLabVersion: String?
    /// Token scopes from `/api/v4/personal_access_tokens/self`. nil if that endpoint was unavailable.
    public var scopes: [String]?
    /// Expiry from token metadata. nil = never expires or unknown.
    public var expiresAt: Date?
    /// Token name from token metadata.
    public var tokenName: String?

    public init(user: GitLabUser, gitLabVersion: String? = nil, scopes: [String]? = nil, expiresAt: Date? = nil, tokenName: String? = nil) {
        self.user = user
        self.gitLabVersion = gitLabVersion
        self.scopes = scopes
        self.expiresAt = expiresAt
        self.tokenName = tokenName
    }

    /// True when the scopes include `read_api` or `api`. Unknown scopes (nil) count as sufficient,
    /// because the validation query itself already succeeded.
    public var hasRequiredScope: Bool {
        guard let scopes else { return true }
        return !Set(scopes.map { $0.lowercased() }).isDisjoint(with: Self.sufficientScopes)
    }

    /// Expiry info derived from this validation.
    public func expiryInfo(checkedAt: Date = .now) -> TokenExpiryInfo {
        TokenExpiryInfo(expiresAt: expiresAt, checkedAt: checkedAt)
    }
}

/// Classification of a token's expiry relative to "now".
public enum TokenExpiryStatus: Hashable, Sendable {
    /// No expiry date (or unknown).
    case noExpiry
    case valid(daysRemaining: Int)
    /// Within `TokenExpiryInfo.warningThreshold`.
    case expiringSoon(daysRemaining: Int)
    case expired
}

/// Known expiry of one instance's token.
public struct TokenExpiryInfo: Codable, Hashable, Sendable {
    /// Warn this long before expiry (7 days).
    public static let warningThreshold: TimeInterval = 7 * 24 * 60 * 60

    /// Expiry date (GitLab reports a day; tokens stop working at the start of that day, UTC).
    public var expiresAt: Date?
    /// When the metadata was read.
    public var checkedAt: Date

    public init(expiresAt: Date?, checkedAt: Date = .now) {
        self.expiresAt = expiresAt
        self.checkedAt = checkedAt
    }

    /// Whole days until expiry (rounded up), nil without an expiry date. 0 or negative when expired.
    public func daysRemaining(now: Date = .now) -> Int? {
        guard let expiresAt else { return nil }
        let interval = expiresAt.timeIntervalSince(now)
        return Int((interval / 86_400).rounded(.up))
    }

    /// Status relative to `now`.
    public func status(now: Date = .now) -> TokenExpiryStatus {
        guard let expiresAt else { return .noExpiry }
        if expiresAt <= now { return .expired }
        let days = max(1, daysRemaining(now: now) ?? 1)
        if expiresAt.timeIntervalSince(now) <= Self.warningThreshold { return .expiringSoon(daysRemaining: days) }
        return .valid(daysRemaining: days)
    }
}
