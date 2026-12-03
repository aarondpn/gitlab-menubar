import Foundation

/// The single gate for URLs before the app opens or fetches them.
///
/// Every URL a server delivers (merge request and pipeline pages, avatars, project pages) is
/// untrusted data. Nothing is handed to the browser or loaded without passing through here:
/// - Only `https` and `http` URLs with a host and without embedded credentials pass; `file:`,
///   `javascript:`, `data:` and custom app schemes never do.
/// - Opening in the browser additionally requires the instance's own origin (scheme + host +
///   port), so a crafted link can't send the user to another site from a trusted-looking row.
/// - Fetching (avatars) allows other hosts (gravatar mirrors) but never with credentials.
public enum LinkPolicy {
    /// `url` is an absolute http(s) URL with a host and no user/password part.
    public static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return false }
        return url.user(percentEncoded: false) == nil && url.password(percentEncoded: false) == nil
    }

    /// The URL to open in the browser for a link delivered by `instance`: resolved against the
    /// instance (relative paths), a web URL, and on the instance's own origin. Nil otherwise.
    public static func browserURL(_ url: URL?, for instance: GitLabInstance) -> URL? {
        guard let resolved = instance.resolve(url), isWebURL(resolved), instance.isOwnOrigin(resolved) else { return nil }
        return resolved
    }

    /// The URL to fetch (without credentials) for an image delivered by `instance`, e.g. an avatar:
    /// resolved against the instance and a web URL. Any host. Nil otherwise.
    public static func fetchURL(_ url: URL?, for instance: GitLabInstance) -> URL? {
        guard let resolved = instance.resolve(url), isWebURL(resolved) else { return nil }
        return resolved
    }

    /// The instance's "create a token" page, if the base URL is usable.
    public static func createTokenURL(for baseURL: URL) -> URL? {
        let instance = GitLabInstance(name: "", baseURL: baseURL)
        return browserURL(instance.createTokenURL, for: instance)
    }
}
