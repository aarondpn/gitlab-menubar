import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Client: lists, fallback, pagination, lookups, validation")
struct ClientFetchTests {
    let baseURL = URL(string: "https://gitlab.example.com")!

    private func client(_ server: FakeGitLabServer, support: FieldSupport = FieldSupport()) -> GitLabClient {
        GitLabClient(baseURL: baseURL, token: "t", transport: server.transport, fieldSupport: support)
    }

    @Test func fetchesThreeListsWithOneRequestEach() async throws {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = [FakeMR(id: 1)]
            $0.lists[.assigned] = [FakeMR(id: 1, assignees: [.me])]
            $0.lists[.reviewRequested] = [FakeMR(id: 2, author: .alex, reviewers: [.init(user: .me, state: "UNREVIEWED")])]
        }
        let fetched = try await client(server).fetchMergeRequests()
        #expect(server.count("list:authoredMergeRequests") == 1)
        #expect(server.count("list:assignedMergeRequests") == 1)
        #expect(server.count("list:reviewRequestedMergeRequests") == 1)
        #expect(fetched.lists[.authored]?.count == 1)
        #expect(fetched.lists[.reviewRequested]?.first?.id == "gid://gitlab/MergeRequest/2")
        #expect(fetched.user.username == "sam.rivera")
        #expect(fetched.gitLabVersion == "17.9.1")
    }

    @Test func eachQueryContainsExactlyOneList() {
        for list in MergeRequestList.allCases {
            let query = GraphQLQueries.mergeRequestList(list)
            let others = MergeRequestList.allCases.filter { $0 != list }
            #expect(query.contains(list.rawValue + "(state: opened, first: 50, sort: UPDATED_DESC, after: $after)"))
            #expect(others.allSatisfy { !query.contains($0.rawValue) })
        }
    }

    @Test func optionalFieldsAreDroppedAndRemembered() async throws {
        let server = FakeGitLabServer()
        server.update {
            $0.missingFields = ["approvalsRequired", "approvalsLeft"]
            $0.lists[.authored] = [FakeMR(id: 1)]
        }
        let support = FieldSupport()
        let client = client(server, support: support)
        let first = try await client.fetchList(.authored)
        #expect(first.nodes.count == 1)
        #expect(await support.unsupported == [.approvalsRequired, .approvalsLeft])
        #expect(server.count("undefinedField") == 1)

        // Memoized: the next fetch sends the reduced query right away.
        _ = try await client.fetchList(.authored)
        #expect(server.count("undefinedField") == 1)
        #expect(server.count("list:authoredMergeRequests") == 2)
        let lastQuery = try #require(server.requests.last?.graphQLQuery)
        #expect(!lastQuery.contains("approvalsRequired"))
    }

    @Test func reducedQueryStillHasEverythingElse() {
        let full = GraphQLQueries.mergeRequestList(.assigned)
        let reduced = GraphQLQueries.mergeRequestList(.assigned, omitting: [.approvalsRequired, .approvalsLeft])
        #expect(full.contains("approvalsRequired") && full.contains("approvalsLeft"))
        #expect(!reduced.contains("approvalsRequired") && !reduced.contains("approvalsLeft"))
        #expect(reduced.contains("detailedMergeStatus") && reduced.contains("mergeRequestInteraction"))
        let minimal = GraphQLQueries.mergeRequestList(.assigned, omitting: Set(OptionalField.allCases))
        #expect(!minimal.contains("mergeRequestInteraction") && !minimal.contains("failedJobsCount"))
        #expect(minimal.contains("headPipeline { id status path detailedStatus { label } }"))
    }

    @Test func undefinedNonOptionalFieldFails() async {
        let server = FakeGitLabServer()
        server.update { $0.missingFields = ["sourceBranch"] }
        await #expect(throws: GitLabError.graphQL(messages: ["Field 'sourceBranch' doesn't exist on type 'MergeRequest'"])) {
            _ = try await client(server).fetchList(.authored)
        }
    }

    @Test func errorsInsideSingleNodesKeepTheRest() async throws {
        let body = #"""
        {"data":{"currentUser":{"id":"gid://gitlab/User/1","username":"sam.rivera","name":"Sam Rivera",
          "authoredMergeRequests":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[null,{"id":"gid://gitlab/MergeRequest/2","iid":"2",
          "webUrl":"https://gitlab.example.com/a/-/merge_requests/2"}]}}},
         "errors":[{"message":"Timeout on headPipeline","path":["currentUser","authoredMergeRequests","nodes",0,"headPipeline"]}]}
        """#
        let client = GitLabClient(baseURL: baseURL, token: "t", transport: FakeTransport(status: 200, body: body))
        let list = try await client.fetchList(.authored)
        #expect(list.nodes.map(\.id) == ["gid://gitlab/MergeRequest/2"])
    }

    @Test func errorsOutsideNodesFailTheList() async {
        let body = #"""
        {"data":{"currentUser":{"id":"gid://gitlab/User/1","username":"u","authoredMergeRequests":null}},
         "errors":[{"message":"Timeout","path":["currentUser","authoredMergeRequests"]}]}
        """#
        let client = GitLabClient(baseURL: baseURL, token: "t", transport: FakeTransport(status: 200, body: body))
        await #expect(throws: GitLabError.graphQL(messages: ["Timeout"])) { _ = try await client.fetchList(.authored) }
    }

    @Test func mixedErrorsAreNotRetried() {
        let errors = [
            GraphQLError(message: "x", extensions: .init(code: "undefinedField", fieldName: "approvalsLeft")),
            GraphQLError(message: "boom"),
        ]
        #expect(OptionalField.undefinedFields(in: errors) == nil)
    }

    @Test func paginationFollowsCursorsAndStopsAtCap() async throws {
        let server = FakeGitLabServer()
        server.update { $0.lists[.authored] = (1...230).map { FakeMR(id: $0) } }
        let fetched = try await client(server).fetchList(.authored)
        #expect(fetched.nodes.count == 200)
        #expect(fetched.truncated)
        #expect(server.count("list:authoredMergeRequests") == 4)
        let cursors = server.requests.compactMap { $0.graphQLVariables["after"] as? String }
        #expect(cursors == ["c50", "c100", "c150"])
        #expect(server.requests.first?.graphQLVariables["after"] == nil)
    }

    @Test func paginationOfExactlyOnePage() async throws {
        let server = FakeGitLabServer()
        server.update { $0.lists[.reviewRequested] = (1...50).map { FakeMR(id: $0) } }
        let fetched = try await client(server).fetchList(.reviewRequested)
        #expect(fetched.nodes.count == 50)
        #expect(!fetched.truncated)
        #expect(server.count("list:reviewRequestedMergeRequests") == 1)
    }

    @Test func paginationStopsWhenCursorDoesNotAdvance() async throws {
        let page = #"{"data":{"currentUser":{"id":"gid://gitlab/User/1","username":"u","name":"U","authoredMergeRequests":{"pageInfo":{"hasNextPage":true,"endCursor":"same"},"nodes":[]}}}}"#
        let transport = FakeTransport(status: 200, body: page)
        let client = GitLabClient(baseURL: baseURL, token: "t", transport: transport)
        _ = try await client.fetchList(.authored)
        #expect(transport.requests.count == 2)
    }

    @Test func oneFailingListFailsTheWholeFetch() async {
        let server = FakeGitLabServer()
        server.update {
            $0.lists[.authored] = [FakeMR(id: 1)]
            $0.failure = .status(502)
            $0.failingList = .reviewRequested
        }
        await #expect(throws: GitLabError.server(status: 502)) { _ = try await client(server).fetchMergeRequests() }
    }

    @Test func lookupStatesChunksAndMaps() async throws {
        let server = FakeGitLabServer()
        var lookups: [String: (state: String, mergeUser: FakeUser?)] = [:]
        for id in 1...25 { lookups["gid://gitlab/MergeRequest/\(id)"] = (id % 2 == 0 ? "merged" : "closed", id % 2 == 0 ? .alex : nil) }
        server.update { $0.lookups = lookups }
        let ids = (1...25).map { "gid://gitlab/MergeRequest/\($0)" } + ["gid://gitlab/MergeRequest/999", "not-a-gid\") { x }"]
        let result = try await client(server).lookupStates(ids: ids)
        #expect(server.count("lookup") == 2)
        #expect(result.count == 25)
        #expect(result["gid://gitlab/MergeRequest/2"]?.state == .merged)
        #expect(result["gid://gitlab/MergeRequest/2"]?.mergeUser?.username == "alex.kim")
        #expect(result["gid://gitlab/MergeRequest/3"]?.state == .closed)
        #expect(result["gid://gitlab/MergeRequest/999"] == nil)
        let queries = server.requests.compactMap(\.graphQLQuery)
        #expect(queries.allSatisfy { !$0.contains("not-a-gid") })
    }

    @Test func lookupQueryShape() throws {
        let query = try #require(GraphQLQueries.mergeRequestStates(ids: ["gid://gitlab/MergeRequest/5", "gid://gitlab/MergeRequest/7"]))
        #expect(query == #"query MergeRequestStates { m0: mergeRequest(id: "gid://gitlab/MergeRequest/5") { id state mergeUser { id username } } m1: mergeRequest(id: "gid://gitlab/MergeRequest/7") { id state mergeUser { id username } } }"#)
        #expect(GraphQLQueries.mergeRequestStates(ids: ["gid://gitlab/Issue/5", "gid://gitlab/MergeRequest/"]) == nil)
    }

    @Test func validateCombinesOwnerAndTokenMetadata() async throws {
        let server = FakeGitLabServer()
        let validation = try await client(server).validate()
        #expect(validation.user.username == "sam.rivera")
        #expect(validation.gitLabVersion == "17.9.1")
        #expect(validation.scopes == ["read_api"])
        #expect(validation.tokenName == "GitLab Menubar")
        let expected = DateParsing.day("2027-06-30")
        #expect(validation.expiresAt == expected)
        #expect(validation.hasRequiredScope)
    }

    @Test func validateToleratesMissingTokenMetadata() async throws {
        let server = FakeGitLabServer()
        server.update { $0.tokenMetadata = nil }
        let validation = try await client(server).validate()
        #expect(validation.scopes == nil)
        #expect(validation.expiresAt == nil)
        #expect(validation.hasRequiredScope)
    }

    @Test func validateToleratesGarbageTokenMetadata() async throws {
        let server = FakeGitLabServer()
        server.update { $0.tokenMetadata = "<html>" }
        let validation = try await client(server).validate()
        #expect(validation.scopes == nil)
    }

    /// The exact shape `GET /api/v4/personal_access_tokens/self` returns on current GitLab (values
    /// invented): null expiry, the broader "api" scope, and keys the app doesn't use.
    static let personalAccessTokenSelf = #"""
    {"id":1,"name":"x","revoked":false,"created_at":"2026-01-01T00:00:00.000Z","description":"","scopes":["api"],"user_id":1,
    "last_used_at":"2026-01-02T00:00:00.000Z","last_used_ips":["192.0.2.1"],"active":true,"granular":false,"expires_at":null}
    """#

    @Test func decodesPersonalAccessTokenSelfShape() async throws {
        let dto = try JSONDecoder().decode(PersonalAccessTokenDTO.self, from: Data(Self.personalAccessTokenSelf.utf8))
        #expect(dto.name == "x")
        #expect(dto.scopes == ["api"])
        #expect(dto.expiresAt == nil)
        #expect(dto.active == true)
        #expect(dto.revoked == false)

        let server = FakeGitLabServer()
        server.update { $0.tokenMetadata = Self.personalAccessTokenSelf }
        let metadata = try #require(await client(server).tokenMetadata())
        #expect(metadata.expiresAt == nil)
        #expect(metadata.scopes == ["api"])
        let validation = try await client(server).validate()
        #expect(validation.scopes == ["api"])
        #expect(validation.expiresAt == nil)
        #expect(validation.hasRequiredScope, "api includes read_api")
        #expect(validation.expiryInfo(checkedAt: TestData.now).status(now: TestData.now) == .noExpiry)
    }

    @Test func validateReportsMissingScope() async throws {
        let server = FakeGitLabServer()
        server.update { $0.tokenMetadata = #"{"scopes":["read_user"],"expires_at":null}"# }
        let validation = try await client(server).validate()
        #expect(validation.hasRequiredScope == false)
        #expect(validation.expiresAt == nil)
    }

    @Test func validateFailsOnRejectedToken() async {
        let server = FakeGitLabServer()
        server.update { $0.failure = .status(401) }
        await #expect(throws: GitLabError.unauthorized) { _ = try await client(server).validate() }
    }
}
