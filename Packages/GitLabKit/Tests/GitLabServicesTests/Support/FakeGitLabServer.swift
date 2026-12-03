import Foundation
import Synchronization
@testable import GitLabServices

/// An invented user on the fake server.
struct FakeUser: Hashable, Sendable {
    var id: Int
    var username: String
    var name: String
    var avatar: String? = nil

    var gid: String { "gid://gitlab/User/\(id)" }

    var json: [String: Any] {
        ["id": gid, "username": username, "name": name, "avatarUrl": avatar as Any? ?? NSNull()]
    }

    static let me = FakeUser(id: 1, username: "sam.rivera", name: "Sam Rivera", avatar: "/uploads/-/system/user/avatar/1/avatar.png")
    static let alex = FakeUser(id: 2, username: "alex.kim", name: "Alex Kim", avatar: "https://avatars.example.net/a.png")
    static let mia = FakeUser(id: 3, username: "mia.chen", name: "Mia Chen")
}

/// An invented merge request on the fake server, rendered in the exact GraphQL shape.
struct FakeMR: Hashable, Sendable {
    struct Review: Hashable, Sendable {
        var user: FakeUser
        var state: String?
        var approved = false
    }

    var id: Int
    var title = "Add request tracing"
    var author: FakeUser = .me
    var assignees: [FakeUser] = []
    var reviewers: [Review] = []
    var approvedBy: [FakeUser] = []
    var draft = false
    var pipelineID: Int? = 900
    var pipelineStatus: String? = "RUNNING"
    var mergeStatus = "NOT_APPROVED"
    var conflicts = false
    var shouldBeRebased = false
    var resolvable = 0
    var resolved = 0
    var updatedAt = "2026-11-30T10:00:00Z"

    var gid: String { "gid://gitlab/MergeRequest/\(id)" }

    func json(supported: (String) -> Bool) -> [String: Any] {
        var node: [String: Any] = [
            "id": gid, "iid": String(id), "title": title,
            "webUrl": "https://gitlab.example.com/platform/api-gateway/-/merge_requests/\(id)",
            "reference": "!\(id)", "draft": draft, "state": "opened",
            "createdAt": "2026-11-28T08:00:00Z", "updatedAt": updatedAt,
            "sourceBranch": "feature/\(id)", "targetBranch": "main",
            "conflicts": conflicts, "shouldBeRebased": shouldBeRebased, "approved": !approvedBy.isEmpty,
            "userNotesCount": 3, "resolvableDiscussionsCount": resolvable, "resolvedDiscussionsCount": resolved,
            "project": ["name": "api-gateway", "fullPath": "platform/api-gateway",
                        "nameWithNamespace": "Platform / API Gateway", "webUrl": "https://gitlab.example.com/platform/api-gateway"],
            "author": author.json,
            "assignees": ["nodes": assignees.map(\.json)],
            "reviewers": ["nodes": reviewers.map { review -> [String: Any] in
                var json = review.user.json
                if supported("mergeRequestInteraction") {
                    json["mergeRequestInteraction"] = ["reviewState": review.state as Any? ?? NSNull(), "approved": review.approved]
                }
                return json
            }],
            "approvedBy": ["nodes": approvedBy.map(\.json)],
            "labels": ["nodes": [["title": "backend", "color": "#1f75cb"]]],
        ]
        if supported("detailedMergeStatus") { node["detailedMergeStatus"] = mergeStatus }
        if supported("autoMergeEnabled") { node["autoMergeEnabled"] = false }
        if supported("approvalsRequired") { node["approvalsRequired"] = 2 }
        if supported("approvalsLeft") { node["approvalsLeft"] = max(0, 2 - approvedBy.count) }
        if let pipelineID, let pipelineStatus {
            var pipeline: [String: Any] = ["id": "gid://gitlab/Ci::Pipeline/\(pipelineID)", "status": pipelineStatus,
                                           "path": "/platform/api-gateway/-/pipelines/\(pipelineID)",
                                           "detailedStatus": ["label": pipelineStatus.lowercased()]]
            if supported("failedJobsCount") { pipeline["failedJobsCount"] = pipelineStatus == "FAILED" ? 1 : 0 }
            node["headPipeline"] = pipeline
        } else {
            node["headPipeline"] = NSNull()
        }
        return node
    }
}

/// A scripted GitLab: answers the app's GraphQL and REST requests from in-memory state, honours
/// `after` cursors, reports `undefinedField` for fields it "lacks", and can be told to fail.
final class FakeGitLabServer: Sendable {
    enum Failure: Sendable {
        case status(Int, headers: [String: String] = [:])
        case transport(URLError.Code)
        case graphQLError(String)
        case html
    }

    struct State: Sendable {
        var user: FakeUser = .me
        var version = "17.9.1"
        var lists: [MergeRequestList: [FakeMR]] = [:]
        /// Fields that produce undefinedField errors.
        var missingFields: Set<String> = []
        var failure: Failure?
        /// Fails only list requests of this kind.
        var failingList: MergeRequestList?
        /// mergeRequest(id:) lookups: gid -> (state, merge user).
        var lookups: [String: (state: String, mergeUser: FakeUser?)] = [:]
        /// MRs (by id) GitLab returns as `null` with a resolver error at the node's path.
        var nullNodes: Set<Int> = []
        /// MRs (by id) returned with `headPipeline: null` and a resolver error inside the node.
        var partialNodes: Set<Int> = []
        /// REST token metadata body, or nil for HTTP 404.
        var tokenMetadata: String? = #"{"name":"GitLab Menubar","scopes":["read_api"],"expires_at":"2027-06-30","active":true,"revoked":false}"#
    }

    private let state: Mutex<State>
    private let log = Mutex<[String]>([])
    private let received = Mutex<[URLRequest]>([])

    /// The transport to hand to the client (one per server, so requests are recorded in one place).
    let transport: FakeTransport

    init(_ state: State = State()) {
        self.state = Mutex(state)
        transport = FakeTransport { _ in throw URLError(.unknown) }
        transport.setHandler { [weak self] request in
            guard let self else { throw URLError(.cancelled) }
            return try self.handle(request)
        }
    }

    func update(_ change: (inout State) -> Void) {
        state.withLock { change(&$0) }
    }

    /// Names of the operations served, in order ("list:authoredMergeRequests", "owner", "lookup", "rest:token", "error").
    var operations: [String] { log.withLock { $0 } }

    func count(_ operation: String) -> Int { operations.filter { $0 == operation }.count }

    /// Every request this server received (through any transport).
    var requests: [URLRequest] { received.withLock { $0 } }

    func handle(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        received.withLock { $0.append(request) }
        let current = state.withLock { $0 }
        let path = request.url?.path() ?? ""
        if path.hasSuffix("/api/v4/personal_access_tokens/self") {
            record("rest:token")
            guard let body = current.tokenMetadata else { return respond(request, 404, #"{"message":"404 Not Found"}"#) }
            return respond(request, 200, body)
        }
        let query = request.graphQLQuery ?? ""
        let list = MergeRequestList.allCases.first { query.contains($0.rawValue + "(") }
        if let failure = current.failure, current.failingList == nil || current.failingList == list {
            record("error")
            switch failure {
            case .status(let code, let headers): return respond(request, code, #"{"message":"error"}"#, headers: headers)
            case .transport(let code): throw URLError(code)
            case .graphQLError(let message): return respond(request, 200, json(["errors": [["message": message]]]))
            case .html: return respond(request, 200, "<html><body>Sign in</body></html>")
            }
        }
        let missing = current.missingFields.filter { query.contains($0) }.sorted()
        if !missing.isEmpty {
            record("undefinedField")
            let errors = missing.map { field -> [String: Any] in
                ["message": "Field '\(field)' doesn't exist on type 'MergeRequest'",
                 "extensions": ["code": "undefinedField", "typeName": "MergeRequest", "fieldName": field]]
            }
            return respond(request, 200, json(["errors": errors]))
        }
        let supported: (String) -> Bool = { query.contains($0) }
        if query.contains("TokenOwner") {
            record("owner")
            return respond(request, 200, json(["data": ["metadata": ["version": current.version], "currentUser": current.user.json]]))
        }
        if query.contains("MergeRequestStates") {
            record("lookup")
            var data: [String: Any] = [:]
            for (index, gid) in Self.lookupIDs(in: query).enumerated() {
                if let entry = current.lookups[gid] {
                    data["m\(index)"] = ["id": gid, "state": entry.state, "mergeUser": entry.mergeUser?.json as Any? ?? NSNull()]
                } else {
                    data["m\(index)"] = NSNull()
                }
            }
            return respond(request, 200, json(["data": data]))
        }
        guard let list else { return respond(request, 400, #"{"errors":[{"message":"unknown query"}]}"#) }
        record("list:" + list.rawValue)
        let all = current.lists[list] ?? []
        let offset = (request.graphQLVariables["after"] as? String).flatMap { Int($0.dropFirst(1)) } ?? 0
        let page = Array(all.dropFirst(offset).prefix(GraphQLQueries.pageSize))
        let next = offset + page.count
        var user = current.user.json
        var errors: [[String: Any]] = []
        let nodes = page.enumerated().map { index, mr -> Any in
            let path: [Any] = ["currentUser", list.rawValue, "nodes", index]
            if current.nullNodes.contains(mr.id) {
                errors.append(["message": "Timeout on MergeRequest.headPipeline", "path": path + ["headPipeline"]])
                return NSNull()
            }
            var node = mr.json(supported: supported)
            if current.partialNodes.contains(mr.id) {
                node["headPipeline"] = NSNull()
                errors.append(["message": "Timeout on MergeRequest.headPipeline", "path": path + ["headPipeline"]])
            }
            return node
        }
        user[list.rawValue] = [
            "pageInfo": ["hasNextPage": next < all.count, "endCursor": "c\(next)"],
            "nodes": nodes,
        ]
        var body: [String: Any] = ["data": ["metadata": ["version": current.version], "currentUser": user]]
        if !errors.isEmpty { body["errors"] = errors }
        return respond(request, 200, json(body))
    }

    private func record(_ operation: String) {
        log.withLock { $0.append(operation) }
    }

    private func respond(_ request: URLRequest, _ status: Int, _ body: String, headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
        (Data(body.utf8), HTTPURLResponse.make(request, status: status, headers: headers))
    }

    private func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    static func lookupIDs(in query: String) -> [String] {
        query.components(separatedBy: "mergeRequest(id: \"").dropFirst().compactMap { $0.split(separator: "\"").first.map(String.init) }
    }
}
