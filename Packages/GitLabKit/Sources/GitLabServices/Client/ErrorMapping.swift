import Foundation
import GitLabCore

/// Maps HTTP responses, GraphQL errors and transport failures onto `GitLabError`. Pure and unit-tested.
enum ErrorMapping {
    /// Maps a non-2xx HTTP response. 3xx means a redirect was refused (cross-origin) or not
    /// followed: `.redirected`. A 403 is `.insufficientScope` only when GitLab said so (see
    /// `indicatesMissingScope`); a proxy's or firewall's 403 is `.forbidden`.
    static func error(forStatus status: Int, headers: [AnyHashable: Any], body: Data = Data(), now: Date = Date()) -> GitLabError {
        let retryAfter = status == 429 || status == 503 ? retryAfterSeconds(headers: headers, now: now) : nil
        if status == 503, let retryAfter { return .rateLimited(retryAfter: retryAfter) }
        let missingScope = status == 403 && indicatesMissingScope(headers: headers, body: body)
        return GitLabError.from(httpStatus: status, retryAfter: retryAfter, indicatesMissingScope: missingScope)
    }

    /// GitLab rejects a token without the needed scope with HTTP 403, an OAuth-style
    /// `WWW-Authenticate: Bearer ... error="insufficient_scope"` header and a JSON body
    /// `{"error":"insufficient_scope", ...}`. Either one is enough.
    static func indicatesMissingScope(headers: [AnyHashable: Any], body: Data) -> Bool {
        let challenge = headers.first { ($0.key as? String)?.caseInsensitiveCompare("WWW-Authenticate") == .orderedSame }?.value as? String
        if challenge?.lowercased().contains("insufficient_scope") == true { return true }
        let prefix = String(decoding: body.prefix(4096), as: UTF8.self).lowercased()
        return prefix.contains("insufficient_scope")
    }

    /// Parses `Retry-After` (delta seconds or an HTTP date). Nil when absent or unparsable.
    static func retryAfterSeconds(headers: [AnyHashable: Any], now: Date = Date()) -> TimeInterval? {
        let value = headers.first { ($0.key as? String)?.caseInsensitiveCompare("Retry-After") == .orderedSame }?.value as? String
        guard let raw = value?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let seconds = TimeInterval(raw), seconds.isFinite { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }

    /// Maps a thrown transport error. Cancellation (task or URLSession) becomes `.cancelled`.
    static func error(forTransportError error: any Error) -> GitLabError {
        if let error = error as? GitLabError { return error }
        if error is CancellationError { return .cancelled }
        // The core mapping covers URLError: TLS/certificate codes -> .tls, cancelled -> .cancelled,
        // unparsable responses -> .decoding, everything else (timeout, DNS, refused, offline) -> .unreachable.
        return GitLabError.from(error)
    }

    /// Maps GraphQL `errors` that are not handled by the optional-field fallback.
    static func error(forGraphQLErrors errors: [GraphQLError]) -> GitLabError {
        let messages = errors.map(\.message).filter { !$0.isEmpty }
        let lowered = messages.map { $0.lowercased() }
        if lowered.contains(where: { $0.contains("rate limit") || $0.contains("too many requests") }) {
            return .rateLimited(retryAfter: nil)
        }
        if lowered.contains(where: { $0.contains("insufficient_scope") || $0.contains("insufficient scope") }) {
            return .insufficientScope
        }
        if lowered.contains(where: { $0 == "invalid token" || $0.contains("token is expired") || $0.contains("token was revoked") }) {
            return .unauthorized
        }
        return .graphQL(messages: messages.isEmpty ? ["The GitLab API returned an error."] : messages)
    }
}
