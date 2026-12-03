import Foundation

/// A configured GitLab server. One account (token) per instance; tokens are NOT part of this model
/// (they live in the Keychain, keyed by `id`).
public struct GitLabInstance: Identifiable, Codable, Hashable, Sendable {
    /// Stable local identifier (also the Keychain account name).
    public var id: UUID
    /// User-chosen display name, e.g. "Work".
    public var name: String
    /// Normalized base URL without trailing slash. May contain a path prefix
    /// (`https://host/gitlab`). Create it with `normalizedBaseURL(from:)`.
    public var baseURL: URL
    /// Disabled instances are kept but neither fetched nor shown.
    public var isEnabled: Bool
    /// The token owner, cached from the last successful validation/fetch.
    public var user: GitLabUser?

    public init(id: UUID = UUID(), name: String, baseURL: URL, isEnabled: Bool = true, user: GitLabUser? = nil) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.isEnabled = isEnabled
        self.user = user
    }

    /// Host name, e.g. `gitlab.example.com`.
    public var host: String { baseURL.host() ?? baseURL.absoluteString }

    /// Host plus path prefix, without scheme ("gitlab.example.com/gitlab"). Good for subtitles.
    public var displayHost: String {
        var text = host
        if let port = baseURL.port { text += ":\(port)" }
        let path = pathPrefix
        return path.isEmpty ? text : text + path
    }

    /// Path prefix of the base URL ("" or e.g. "/gitlab"), never with a trailing slash.
    public var pathPrefix: String {
        var path = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        while path.hasSuffix("/") { path.removeLast() }
        return path
    }

    /// `<base>/api/graphql`.
    public var graphQLURL: URL { baseURL.appending(path: "api/graphql") }

    /// `<base>/api/v4` (REST, used for token metadata).
    public var restAPIURL: URL { baseURL.appending(path: "api/v4") }

    /// Page that pre-fills a new personal access token named "GitLab Menubar" with the read_api scope.
    public var createTokenURL: URL { Self.createTokenURL(for: baseURL) }

    /// Page that pre-fills a new personal access token for an arbitrary (normalized) base URL.
    public static func createTokenURL(for baseURL: URL) -> URL {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/-/user_settings/personal_access_tokens?name=GitLab%20Menubar&scopes=read_api") ?? baseURL
    }

    /// Normalizes user input into a base URL: trims, adds `https://` when the scheme is missing,
    /// lowercases the host, drops query/fragment, credentials, trailing slashes, a trailing
    /// `/api/graphql` or `/api/v4`, and anything from `/-/` on (pasted page URLs).
    ///
    /// Only https is accepted: plain `http://` throws `.insecureBaseURL` (the token must never
    /// travel unencrypted, and App Transport Security would block it anyway); anything else that
    /// is unusable (no host, other schemes, spaces) throws `.invalidBaseURL`.
    public static func validatedBaseURL(from input: String) throws(GitLabError) -> URL {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { throw .invalidBaseURL }
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text), let scheme = components.scheme?.lowercased() else {
            throw .invalidBaseURL
        }
        if scheme == "http" { throw .insecureBaseURL }
        guard scheme == "https", let host = components.host, !host.isEmpty else { throw .invalidBaseURL }
        components.scheme = scheme
        components.host = host.lowercased()
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        var path = components.percentEncodedPath
        if let range = path.range(of: "/-/") { path = String(path[..<range.lowerBound]) }
        if path.hasSuffix("/-") { path.removeLast(2) }
        while path.hasSuffix("/") { path.removeLast() }
        for suffix in ["/api/graphql", "/api/v4"] where path.lowercased().hasSuffix(suffix) {
            path.removeLast(suffix.count)
        }
        while path.hasSuffix("/") { path.removeLast() }
        components.percentEncodedPath = path
        guard let url = components.url else { throw .invalidBaseURL }
        return url
    }

    /// `validatedBaseURL(from:)`, or nil for unusable input.
    public static func normalizedBaseURL(from input: String) -> URL? {
        try? validatedBaseURL(from: input)
    }

    /// Resolves a possibly relative URL delivered by this server (avatar, pipeline path) into an
    /// absolute URL. Absolute URLs are returned unchanged. Relative paths are resolved against the
    /// instance origin; the base URL's path prefix is added unless the path already starts with it.
    public func resolve(_ url: URL?) -> URL? {
        guard let url else { return nil }
        if url.scheme != nil { return url }
        let raw = url.relativeString
        if raw.isEmpty { return nil }
        if raw.hasPrefix("//") { return URL(string: (baseURL.scheme ?? "https") + ":" + raw) }
        guard var origin = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        origin.percentEncodedPath = ""
        origin.query = nil
        origin.fragment = nil
        guard let originString = origin.string else { return nil }
        var path = raw.hasPrefix("/") ? raw : "/" + raw
        let prefix = pathPrefix
        if !prefix.isEmpty, path != prefix, !path.hasPrefix(prefix + "/"), !path.hasPrefix(prefix + "?") {
            path = prefix + path
        }
        return URL(string: originString + path)
    }

    /// True when `url` points at this instance's own scheme + host + port. The access token may
    /// ONLY be attached to requests for which this returns true.
    public func isOwnOrigin(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), let ownHost = baseURL.host()?.lowercased() else { return false }
        return host == ownHost
            && url.scheme?.lowercased() == baseURL.scheme?.lowercased()
            && (url.port ?? Self.defaultPort(url.scheme)) == (baseURL.port ?? Self.defaultPort(baseURL.scheme))
    }

    private static func defaultPort(_ scheme: String?) -> Int {
        scheme?.lowercased() == "http" ? 80 : 443
    }
}
