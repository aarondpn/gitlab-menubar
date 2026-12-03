import Foundation

/// What the UI should offer to fix an error or notice.
public enum RecoveryAction: String, Codable, Hashable, Sendable, CaseIterable {
    /// Nothing to do.
    case none
    /// Refresh again now.
    case retry
    /// Refresh later (rate limited); a button may still trigger a refresh.
    case retryLater
    /// Enter a new token for the instance (Settings > Instances).
    case updateToken
    /// Edit the instance (base URL etc.).
    case editInstance
    /// Connect a first instance (onboarding).
    case addInstance
    /// Open the app's Settings window.
    case openSettings
    /// Open macOS System Settings > Notifications.
    case openSystemNotificationSettings

    /// Button title ("Try Again", "Update Token", ...). Empty for `.none`.
    public var title: String {
        switch self {
        case .none: ""
        case .retry: "Try Again"
        case .retryLater: "Try Again"
        case .updateToken: "Update Token"
        case .editInstance: "Edit Instance"
        case .addInstance: "Connect GitLab"
        case .openSettings: "Open Settings"
        case .openSystemNotificationSettings: "Open System Settings"
        }
    }
}

/// Every failure the app can present. Backends map transport/HTTP/GraphQL/Keychain failures into
/// this type; the UI only ever shows `title`, `explanation` and `recovery`.
public enum GitLabError: Error, Codable, Hashable, Sendable {
    /// HTTP 401 / token rejected (expired or revoked).
    case unauthorized
    /// The token lacks `read_api` (GitLab's `insufficient_scope` answer, or the scope list says so).
    case insufficientScope
    /// HTTP 403 without a sign of a missing scope: a proxy, firewall or sign-in wall refused the
    /// request, or the account is blocked.
    case forbidden
    /// The base URL is not a usable https URL (no host, unsupported scheme, ...).
    case invalidBaseURL
    /// The base URL uses plain http. The app only talks HTTPS, so the token never travels unencrypted.
    case insecureBaseURL
    /// The server redirected an API request to another origin (or the redirect was not followed):
    /// usually not the GitLab base URL, or a sign-in proxy in front of GitLab.
    case redirected(status: Int)
    /// Host not reachable (DNS, connection refused, timeout, offline). Normal when the VPN is down.
    case unreachable(detail: String?)
    /// TLS handshake / certificate failure.
    case tls(detail: String?)
    /// HTTP 429 or GraphQL rate limit. `retryAfter` in seconds when the server said so.
    case rateLimited(retryAfter: TimeInterval?)
    /// Any other non-success HTTP status.
    case server(status: Int)
    /// The response could not be decoded (not a GitLab API, proxy login page, ...).
    case decoding(detail: String)
    /// GraphQL `errors` that could not be handled.
    case graphQL(messages: [String])
    /// The token could not be read from the Keychain (access denied/cancelled, item missing).
    case tokenUnavailable
    /// The Keychain is locked (e.g. right after wake, before unlock). Retried automatically.
    case keychainLocked
    /// The operation was cancelled. Never shown as a failure.
    case cancelled

    /// Short title, e.g. "Can't reach GitLab".
    public var title: String {
        switch self {
        case .unauthorized: "Token rejected"
        case .insufficientScope: "Token lacks permission"
        case .forbidden: "Access denied"
        case .invalidBaseURL: "Invalid server address"
        case .insecureBaseURL: "HTTPS required"
        case .redirected: "Unexpected redirect"
        case .unreachable: "Can't reach GitLab"
        case .tls: "Secure connection failed"
        case .rateLimited: "Too many requests"
        case .server(let status) where status == 404: "GitLab API not found"
        case .server: "GitLab server error"
        case .decoding: "Unexpected response"
        case .graphQL: "GitLab reported an error"
        case .tokenUnavailable: "Token unavailable"
        case .keychainLocked: "Keychain locked"
        case .cancelled: "Cancelled"
        }
    }

    /// One or two sentences explaining what happened and what to do.
    public var explanation: String {
        switch self {
        case .unauthorized:
            "GitLab didn't accept the access token. It may have expired, been revoked or been copied incompletely."
        case .insufficientScope:
            "The access token can't read the API. It needs the \(TokenValidation.requiredScope) scope."
        case .forbidden:
            "The server refused the request (HTTP 403). A proxy, firewall or sign-in page may be in the way, or the account may be blocked."
        case .invalidBaseURL:
            "Enter the address of your GitLab server, like https://gitlab.example.com."
        case .insecureBaseURL:
            "GitLab Menubar only connects over HTTPS, so your token is never sent unencrypted. Use the server's https:// address."
        case .redirected(let status):
            "The server sent the request elsewhere (HTTP \(status)). The address is probably not the GitLab base URL, or a sign-in page or proxy sits in front of it."
        case .unreachable:
            "The server didn't respond. If it's only available through a VPN, check that you're connected."
        case .tls:
            "The server's certificate couldn't be verified. Check the base URL, or whether a proxy intercepts the connection."
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter > 0 {
                "GitLab is limiting requests right now. The app will try again in \(Int(retryAfter.rounded(.up))) seconds."
            } else {
                "GitLab is limiting requests right now. The app will try again shortly."
            }
        case .server(let status) where status == 404:
            "The server answered with HTTP 404. Check that the base URL points at a GitLab instance."
        case .server(let status):
            "The server answered with HTTP \(status). This is usually temporary."
        case .decoding:
            "The server's answer couldn't be read. Check that the base URL points at a GitLab instance and not a login page."
        case .graphQL(let messages):
            messages.isEmpty ? "The request failed." : messages.prefix(3).joined(separator: " ")
        case .tokenUnavailable:
            "The token couldn't be read from the Keychain. Allow access when macOS asks, or enter the token again."
        case .keychainLocked:
            "The Keychain is locked, so the token can't be read yet. The app tries again automatically once your Mac is unlocked."
        case .cancelled:
            "The request was cancelled."
        }
    }

    /// The suggested recovery action.
    public var recovery: RecoveryAction {
        switch self {
        case .unauthorized, .insufficientScope: .updateToken
        case .forbidden: .retry
        case .invalidBaseURL, .insecureBaseURL, .redirected: .editInstance
        case .unreachable: .retry
        case .tls: .editInstance
        case .rateLimited: .retryLater
        case .server(let status) where status == 404: .editInstance
        case .server, .graphQL: .retry
        case .decoding: .editInstance
        case .tokenUnavailable, .keychainLocked: .retry
        case .cancelled: .none
        }
    }

    /// Token rejected, missing scope, or unavailable: the user must act in Settings or the Keychain prompt.
    public var isAuthenticationProblem: Bool {
        switch self {
        case .unauthorized, .insufficientScope, .tokenUnavailable: true
        default: false
        }
    }

    /// The instance's address can't work as entered (invalid or plain http): only editing it helps.
    public var isConfigurationProblem: Bool {
        switch self {
        case .invalidBaseURL, .insecureBaseURL: true
        default: false
        }
    }

    /// Network-level problem (unreachable/TLS) — usually "VPN is down".
    public var isConnectivityProblem: Bool {
        switch self {
        case .unreachable, .tls: true
        default: false
        }
    }

    /// Worth retrying automatically with back-off.
    public var isTransient: Bool {
        switch self {
        case .unreachable, .rateLimited, .server, .keychainLocked, .cancelled: true
        default: false
        }
    }

    /// Maps an HTTP status code (non-2xx) to an error. A 403 only means "missing scope" when the
    /// response said so (`indicatesMissingScope`: GitLab answers `insufficient_scope` in the
    /// `WWW-Authenticate` header and the body); any other 403 (proxy, firewall) is `.forbidden`.
    public static func from(httpStatus status: Int, retryAfter: TimeInterval? = nil, indicatesMissingScope: Bool = false) -> GitLabError {
        switch status {
        case 300..<400: .redirected(status: status)
        case 401: .unauthorized
        case 403: indicatesMissingScope ? .insufficientScope : .forbidden
        case 429: .rateLimited(retryAfter: retryAfter)
        default: .server(status: status)
        }
    }

    /// Maps any thrown error (URLError, DecodingError, CancellationError, GitLabError) to a GitLabError.
    public static func from(_ error: any Error) -> GitLabError {
        if let error = error as? GitLabError { return error }
        if error is CancellationError { return .cancelled }
        if let error = error as? DecodingError { return .decoding(detail: String(describing: error)) }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled:
                return .cancelled
            case .appTransportSecurityRequiresSecureConnection:
                return .insecureBaseURL
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
                 .clientCertificateRequired:
                return .tls(detail: error.localizedDescription)
            case .userAuthenticationRequired:
                return .unauthorized
            case .badServerResponse, .cannotParseResponse, .cannotDecodeContentData, .cannotDecodeRawData, .zeroByteResource:
                return .decoding(detail: error.localizedDescription)
            default:
                return .unreachable(detail: error.localizedDescription)
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return .from(URLError(URLError.Code(rawValue: nsError.code)))
        }
        return .graphQL(messages: [error.localizedDescription])
    }
}

extension GitLabError: LocalizedError {
    public var errorDescription: String? { title }
    public var failureReason: String? { explanation }
    public var recoverySuggestion: String? { recovery == .none ? nil : recovery.title }
}
