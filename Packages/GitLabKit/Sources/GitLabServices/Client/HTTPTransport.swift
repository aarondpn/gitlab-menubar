import Foundation
import GitLabCore

/// Sends one HTTP request. The seam between the GitLab client and the network: tests inject a fake,
/// the app uses `URLSessionTransport`.
protocol HTTPTransport: Sendable {
    /// Performs `request` and returns the body with the HTTP response. Throws transport errors
    /// (`URLError`, `CancellationError`); HTTP status codes are NOT errors at this level.
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// `HTTPTransport` on an ephemeral `URLSession`: no cookies, no cache, no credential storage,
/// 15 s request timeout, and a redirect guard that never carries the token to another origin.
final class URLSessionTransport: HTTPTransport {
    /// Request timeout required by the spec.
    static let requestTimeout: TimeInterval = 15
    /// Largest response body accepted. Real answers are a few hundred KB (200 MRs per list); a
    /// hostile or broken server must not make the app buffer without bound.
    static let maxResponseBytes = 16 * 1024 * 1024

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.timeoutIntervalForResource = Self.requestTimeout * 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": AppIdentity.userAgent]
        session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        do {
            let data = try await ResponseLimit.collect(bytes, expectedLength: response.expectedContentLength,
                                                       limit: Self.maxResponseBytes)
            return (data, http)
        } catch {
            bytes.task.cancel()
            throw error
        }
    }
}

/// Reads a response body with a hard size cap (checked against `Content-Length` up front and
/// while streaming). Pure over any byte sequence, so it is unit-tested.
enum ResponseLimit {
    static func collect<Bytes: AsyncSequence>(_ bytes: Bytes, expectedLength: Int64, limit: Int) async throws -> Data
    where Bytes.Element == UInt8 {
        if expectedLength > Int64(limit) { throw tooLarge }
        var data = Data()
        if expectedLength > 0 { data.reserveCapacity(Int(expectedLength)) }
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { throw tooLarge }
        }
        return data
    }

    static let tooLarge = GitLabError.decoding(detail: "The server's response is too large.")
}

/// Decides what happens on an HTTP redirect. Pure, so it is unit-tested.
enum RedirectPolicy {
    /// Returns the request to follow, or nil to stop and hand the 3xx response to the caller.
    ///
    /// Same origin (scheme + host + port, checked with the core helper): follow, keeping headers.
    /// Any other origin: do not follow. The token must never leave the instance's origin, and a
    /// cross-origin redirect of an API call means the base URL is wrong (SSO page, http->https, ...).
    static func redirect(from original: URL?, to proposed: URLRequest) -> URLRequest? {
        guard let original, let target = proposed.url else { return nil }
        let origin = GitLabInstance(name: "", baseURL: original)
        guard origin.isOwnOrigin(target) else { return nil }
        return proposed
    }
}

/// Session delegate that applies `RedirectPolicy`. Stateless, therefore Sendable.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        let original = task.originalRequest?.url
        let decision = RedirectPolicy.redirect(from: original, to: request)
        if decision == nil { Log.client.notice("Refused a redirect to another origin (HTTP \(response.statusCode))") }
        return decision
    }
}
