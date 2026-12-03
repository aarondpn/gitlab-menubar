import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Request building, auth origin rule, redirects")
struct ClientRequestTests {
    let instance = GitLabInstance(name: "Prefixed", baseURL: URL(string: "https://git.example.org/gitlab")!)

    @Test func graphQLRequestKeepsPathPrefixAndHeaders() throws {
        let builder = RequestBuilder(instance: instance, token: "glpat-test-token")
        let request = builder.graphQL(query: "query { x }", variables: ["after": .string("abc")])
        #expect(request.url?.absoluteString == "https://git.example.org/gitlab/api/graphql")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer glpat-test-token")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("GitLabMenubar/") == true)
        #expect(request.timeoutInterval == 15)
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.graphQLQuery == "query { x }")
        #expect(request.graphQLVariables["after"] as? String == "abc")
    }

    @Test func restRequestUsesAPIv4UnderPrefix() {
        let request = RequestBuilder(instance: instance, token: "t").rest(path: "personal_access_tokens/self")
        #expect(request.url?.absoluteString == "https://git.example.org/gitlab/api/v4/personal_access_tokens/self")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    @Test func noVariablesMeansNoVariablesKey() throws {
        let request = RequestBuilder(instance: instance, token: "t").graphQL(query: "query { x }")
        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["variables"] == nil)
    }

    @Test(arguments: [
        ("https://git.example.org/gitlab/api/graphql", true),
        ("https://git.example.org:443/other", true),
        ("https://GIT.example.org/x", true),
        ("http://git.example.org/gitlab/api/graphql", false),
        ("https://git.example.org:8443/gitlab", false),
        ("https://avatars.example.net/avatar.png", false),
        ("https://example.org/gitlab", false),
        ("https://git.example.org.evil.example/gitlab", false),
    ])
    func tokenOnlyForOwnOrigin(url: String, attached: Bool) throws {
        let builder = RequestBuilder(instance: instance, token: "secret")
        let request = builder.request(for: try #require(URL(string: url)), method: "GET")
        #expect((request.value(forHTTPHeaderField: "Authorization") != nil) == attached)
    }

    @Test func emptyTokenSendsNoHeader() {
        let request = RequestBuilder(instance: instance, token: "").graphQL(query: "q")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func clientDescriptionNeverContainsToken() {
        let client = GitLabClient(baseURL: instance.baseURL, token: "glpat-supersecret", transport: FakeTransport(status: 200))
        #expect(!String(describing: client).contains("supersecret"))
    }

    // MARK: Redirects

    @Test func sameOriginRedirectIsFollowed() throws {
        let original = URL(string: "https://git.example.org/gitlab/api/graphql")!
        var proposed = URLRequest(url: URL(string: "https://git.example.org/gitlab/api/graphql/")!)
        proposed.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        let followed = try #require(RedirectPolicy.redirect(from: original, to: proposed))
        #expect(followed.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    }

    @Test(arguments: [
        "https://sso.example.com/login",
        "http://git.example.org/gitlab/api/graphql",
        "https://git.example.org:8443/gitlab/api/graphql",
    ])
    func crossOriginRedirectIsRefused(target: String) {
        let original = URL(string: "https://git.example.org/gitlab/api/graphql")!
        var proposed = URLRequest(url: URL(string: target)!)
        proposed.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        #expect(RedirectPolicy.redirect(from: original, to: proposed) == nil)
    }

    @Test func redirectWithoutOriginalIsRefused() {
        #expect(RedirectPolicy.redirect(from: nil, to: URLRequest(url: URL(string: "https://git.example.org")!)) == nil)
    }

    @Test func refusedRedirectSurfacesAsBaseURLProblem() async {
        let client = GitLabClient(baseURL: instance.baseURL, token: "t",
                                  transport: FakeTransport(status: 302, headers: ["Location": "https://sso.example.com/login"]))
        await #expect(throws: GitLabError.self) { try await client.tokenOwner() }
        do {
            _ = try await client.tokenOwner()
        } catch {
            #expect(error == .redirected(status: 302))
            #expect(error.recovery == .editInstance)
        }
    }
}

