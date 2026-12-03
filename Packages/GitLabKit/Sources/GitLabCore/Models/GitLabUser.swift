import Foundation

/// A GitLab user as returned by the GraphQL API.
public struct GitLabUser: Identifiable, Codable, Hashable, Sendable {
    /// GraphQL global id, e.g. `gid://gitlab/User/42`.
    public var id: String
    /// Login name without the leading `@`.
    public var username: String
    /// Display name. May be empty on some servers; use `displayName` for UI.
    public var name: String
    /// Avatar URL exactly as delivered by the server. May be relative (`/uploads/...`) or point
    /// to another host (e.g. a gravatar mirror). Load it only through `LinkPolicy.fetchURL(_:for:)`
    /// (or `MergeRequestItem.avatarURL(for:)`), never with the token.
    public var avatarURL: URL?

    public init(id: String, username: String, name: String, avatarURL: URL? = nil) {
        self.id = id
        self.username = username
        self.name = name
        self.avatarURL = avatarURL
    }

    /// `name`, falling back to `username` when the name is empty.
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? username : trimmed
    }

    /// `@username`.
    public var handle: String { "@" + username }

    /// Up to two uppercase initials for avatar placeholders ("Sam Rivera" -> "SR").
    public var initials: String {
        let parts = displayName.split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "-" || $0 == "_" })
        let letters = parts.prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// True when both values describe the same account (matching id, or username as a fallback).
    public func isSameUser(as other: GitLabUser) -> Bool {
        if !id.isEmpty, !other.id.isEmpty { return id == other.id }
        return username.caseInsensitiveCompare(other.username) == .orderedSame
    }
}
