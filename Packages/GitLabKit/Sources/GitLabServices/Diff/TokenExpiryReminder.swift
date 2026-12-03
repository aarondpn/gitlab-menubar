import Foundation
import GitLabCore

/// When to post the "token expires soon" notification: while the token is within the warning
/// window, at most once per calendar day per instance.
enum TokenExpiryReminder {
    static func isDue(expiry: TokenExpiryInfo?, lastSentAt: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let expiry, case .expiringSoon = expiry.status(now: now) else { return false }
        guard let lastSentAt else { return true }
        return !calendar.isDate(lastSentAt, inSameDayAs: now)
    }

    /// How often token metadata is re-read in the background (expiry can change when a token is rotated).
    static let metadataRefreshInterval: TimeInterval = 24 * 60 * 60
}
