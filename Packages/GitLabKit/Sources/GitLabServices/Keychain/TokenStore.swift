import Foundation
import GitLabCore

/// Stores one access token per instance. Errors are always `GitLabError.tokenUnavailable`.
protocol TokenStore: Sendable {
    /// The token of `instanceID`. Implementations read the backing store at most once per launch.
    func token(for instanceID: UUID) async throws(GitLabError) -> String
    /// Saves (adds or replaces) the token.
    func setToken(_ token: String, for instanceID: UUID) async throws(GitLabError)
    /// Deletes the token. Missing items are not an error.
    func deleteToken(for instanceID: UUID) async
    /// Forgets remembered read failures so the next `token(for:)` asks the backing store again
    /// (user-initiated retry after a denied Keychain prompt).
    func resetFailures() async
}
