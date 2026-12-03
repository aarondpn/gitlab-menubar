import Foundation

/// When the add/edit instance sheet may send a token to a server.
///
/// The token is only sent after an explicit action for the address as it stands ("Check
/// Connection", Return, the primary button): editing the address never sends anything, because
/// a half-typed or mistyped host may belong to someone else. After the user confirmed an address
/// (or, when editing, for the saved address), changing only the token may check automatically.
public struct ConnectionCheckGate: Hashable, Sendable {
    /// What the user just changed.
    public enum Edit: Hashable, Sendable {
        case address
        case token
    }

    /// The address the user explicitly confirmed (normalized).
    public private(set) var confirmedURL: URL?

    /// `confirmedURL`: the saved address when editing an instance, nil when adding one.
    public init(confirmedURL: URL? = nil) {
        self.confirmedURL = confirmedURL
    }

    /// The user explicitly asked to check or save with `url`.
    public mutating func confirm(_ url: URL) {
        confirmedURL = url
    }

    /// Whether an edit may trigger an automatic check of `url` + `token`: only token edits, only
    /// with a non-blank token, and only for exactly the confirmed address.
    public func allowsAutomaticCheck(after edit: Edit, url: URL?, token: String) -> Bool {
        guard edit == .token, let url, let confirmedURL, url == confirmedURL else { return false }
        return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
