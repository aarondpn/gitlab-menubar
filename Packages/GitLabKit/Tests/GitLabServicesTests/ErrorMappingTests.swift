import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Error mapping")
struct ErrorMappingTests {
    let baseURL = URL(string: "https://gitlab.example.com")!

    private func error(for transport: FakeTransport) async -> GitLabError? {
        let client = GitLabClient(baseURL: baseURL, token: "t", transport: transport)
        do {
            _ = try await client.tokenOwner()
            return nil
        } catch {
            return error
        }
    }

    @Test(arguments: [
        (401, GitLabError.unauthorized),
        (403, GitLabError.forbidden),
        (302, GitLabError.redirected(status: 302)),
        (307, GitLabError.redirected(status: 307)),
        (404, GitLabError.server(status: 404)),
        (500, GitLabError.server(status: 500)),
        (502, GitLabError.server(status: 502)),
        (503, GitLabError.server(status: 503)),
        (429, GitLabError.rateLimited(retryAfter: nil)),
    ])
    func httpStatus(status: Int, expected: GitLabError) async {
        #expect(await error(for: FakeTransport(status: status)) == expected)
    }

    @Test func forbiddenWithGitLabScopeChallengeIsInsufficientScope() async {
        let header = #"Bearer realm="Protected by OAuth 2.0", error="insufficient_scope", error_description="The request requires higher privileges than provided by the access token.", scope="api read_api""#
        #expect(await error(for: FakeTransport(status: 403, headers: ["WWW-Authenticate": header])) == .insufficientScope)
    }

    @Test func forbiddenWithScopeErrorBodyIsInsufficientScope() async {
        let body = #"{"error":"insufficient_scope","error_description":"The request requires higher privileges than provided by the access token.","scope":"api read_api"}"#
        #expect(await error(for: FakeTransport(status: 403, body: body)) == .insufficientScope)
    }

    @Test func proxyForbiddenIsNotAScopeProblem() async {
        let html = "<html><body><h1>403 Forbidden</h1>Access denied by policy</body></html>"
        let result = await error(for: FakeTransport(status: 403, body: html, headers: ["Content-Type": "text/html"]))
        #expect(result == .forbidden)
        #expect(result?.isAuthenticationProblem == false)
        #expect(await error(for: FakeTransport(status: 403, body: #"{"message":"403 Forbidden"}"#)) == .forbidden)
    }

    @Test func rateLimitWithRetryAfterSeconds() async {
        #expect(await error(for: FakeTransport(status: 429, headers: ["Retry-After": "42"])) == .rateLimited(retryAfter: 42))
    }

    @Test func serviceUnavailableWithRetryAfterIsRateLimited() async {
        #expect(await error(for: FakeTransport(status: 503, headers: ["Retry-After": "120"])) == .rateLimited(retryAfter: 120))
    }

    @Test func retryAfterHTTPDate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let header = formatter.string(from: now.addingTimeInterval(90))
        #expect(ErrorMapping.retryAfterSeconds(headers: ["retry-after": header], now: now) == 90)
        #expect(ErrorMapping.retryAfterSeconds(headers: ["Retry-After": "soon"], now: now) == nil)
        #expect(ErrorMapping.retryAfterSeconds(headers: [:], now: now) == nil)
    }

    @Test(arguments: [
        URLError.Code.timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
        .notConnectedToInternet, .dnsLookupFailed,
    ])
    func unreachable(code: URLError.Code) async {
        let result = await error(for: FakeTransport { _ in throw URLError(code) })
        guard case .unreachable? = result else { Issue.record("expected .unreachable, got \(String(describing: result))"); return }
        #expect(result?.isConnectivityProblem == true)
    }

    @Test(arguments: [
        URLError.Code.secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot, .clientCertificateRequired,
    ])
    func tls(code: URLError.Code) async {
        let result = await error(for: FakeTransport { _ in throw URLError(code) })
        guard case .tls? = result else { Issue.record("expected .tls, got \(String(describing: result))"); return }
    }

    @Test func urlSessionCancellation() async {
        #expect(await error(for: FakeTransport { _ in throw URLError(.cancelled) }) == .cancelled)
    }

    @Test func taskCancellation() async {
        #expect(await error(for: FakeTransport { _ in throw CancellationError() }) == .cancelled)
    }

    @Test func htmlLoginPageIsDecodingError() async {
        let result = await error(for: FakeTransport(status: 200, body: "<html>Sign in</html>"))
        guard case .decoding? = result else { Issue.record("expected .decoding, got \(String(describing: result))"); return }
    }

    @Test func nullCurrentUserIsUnauthorized() async {
        let body = #"{"data":{"metadata":{"version":"17.0.0"},"currentUser":null}}"#
        #expect(await error(for: FakeTransport(status: 200, body: body)) == .unauthorized)
    }

    @Test func graphQLErrorsKeepMessages() async {
        let body = #"{"errors":[{"message":"Internal server error"},{"message":"Second"}]}"#
        #expect(await error(for: FakeTransport(status: 200, body: body)) == .graphQL(messages: ["Internal server error", "Second"]))
    }

    @Test func graphQLErrorsIn400Body() async {
        let body = #"{"errors":[{"message":"Query has complexity of 393, which exceeds max complexity of 250"}]}"#
        let result = await error(for: FakeTransport(status: 400, body: body))
        #expect(result == .graphQL(messages: ["Query has complexity of 393, which exceeds max complexity of 250"]))
    }

    @Test func graphQLMessageClassification() {
        #expect(ErrorMapping.error(forGraphQLErrors: [GraphQLError(message: "Rate limit exceeded")]) == .rateLimited(retryAfter: nil))
        #expect(ErrorMapping.error(forGraphQLErrors: [GraphQLError(message: "insufficient_scope")]) == .insufficientScope)
        #expect(ErrorMapping.error(forGraphQLErrors: [GraphQLError(message: "Invalid token")]) == .unauthorized)
        #expect(ErrorMapping.error(forGraphQLErrors: []) == .graphQL(messages: ["The GitLab API returned an error."]))
    }

    @Test func plain400WithoutErrorsIsServerError() async {
        #expect(await error(for: FakeTransport(status: 400, body: "bad")) == .server(status: 400))
    }
}
