import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

/// Developer-only checks against a real GitLab. Both tests are skipped unless an environment
/// variable is set; nothing here touches the network.
///
/// 1. `GITLAB_MENUBAR_QUERY_DUMP=<dir>` writes the exact GraphQL documents the app sends, so they
///    can be run against a real server by hand.
/// 2. `GITLAB_MENUBAR_LIVE_DIR=<dir>` decodes and maps real responses saved in that directory
///    (`list-<name>.json`, `token-owner.json`, `lookup.json`). Keep real data out of the repository.
@Suite("Live verification (opt-in)")
struct LiveVerificationTests {
    static let dumpDirectory = ProcessInfo.processInfo.environment["GITLAB_MENUBAR_QUERY_DUMP"]
    static let liveDirectory = ProcessInfo.processInfo.environment["GITLAB_MENUBAR_LIVE_DIR"]

    static func name(_ list: MergeRequestList) -> String {
        switch list {
        case .authored: "authored"
        case .assigned: "assigned"
        case .reviewRequested: "review-requested"
        }
    }

    @Test(.enabled(if: dumpDirectory != nil))
    func dumpQueries() throws {
        let directory = URL(filePath: try #require(Self.dumpDirectory), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func save(_ text: String, _ file: String) throws {
            try text.write(to: directory.appending(path: file), atomically: true, encoding: .utf8)
        }
        for list in MergeRequestList.allCases {
            try save(GraphQLQueries.mergeRequestList(list), "list-\(Self.name(list)).graphql")
            try save(GraphQLQueries.mergeRequestList(list, omitting: [.approvalsRequired, .approvalsLeft]), "list-\(Self.name(list))-reduced.graphql")
        }
        try save(GraphQLQueries.tokenOwner, "token-owner.graphql")
        let ids = (ProcessInfo.processInfo.environment["GITLAB_MENUBAR_LOOKUP_IDS"] ?? "gid://gitlab/MergeRequest/1")
            .split(separator: ",").map(String.init)
        try save(try #require(GraphQLQueries.mergeRequestStates(ids: ids)), "lookup.graphql")
    }

    @Test(.enabled(if: liveDirectory != nil))
    func decodeAndMapRealResponses() throws {
        let directory = URL(filePath: try #require(Self.liveDirectory), directoryHint: .isDirectory)
        let instance = GitLabInstance(name: "Live", baseURL: URL(string: "https://gitlab.example.com")!)
        let decoder = JSONDecoder()
        var lists: [MergeRequestList: [MergeRequestDTO]] = [:]
        var user: UserDTO?
        var version: String?
        var total = 0
        for list in MergeRequestList.allCases {
            let file = directory.appending(path: "list-\(Self.name(list)).json")
            let data = try Data(contentsOf: file)
            let response = try decoder.decode(GraphQLResponse<MergeRequestListData>.self, from: data)
            #expect(response.errorList.isEmpty, "\(list.rawValue): \(response.errorList.map(\.message))")
            let currentUser = try #require(response.data?.currentUser)
            let connection = try #require(currentUser.connection(for: list))
            let nodes = connection.nodes?.elements ?? []
            #expect(connection.nodes?.skipped == 0, "\(list.rawValue): nodes that failed to decode")
            let raw = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let rawNodes = ((((raw["data"] as? [String: Any])?["currentUser"] as? [String: Any])?[list.rawValue] as? [String: Any])?["nodes"] as? [Any]) ?? []
            #expect(nodes.count == rawNodes.count)
            for node in nodes {
                let mr = MergeRequestMapper.mergeRequest(from: node, role: list.role, instance: instance, fetchedAt: .now)
                #expect(mr != nil, "node failed to map")
                if let mr {
                    #expect(mr.iid > 0)
                    #expect(mr.webURL.scheme == "https" || mr.webURL.scheme == "http")
                    #expect(!mr.project.fullPath.isEmpty)
                    if case .unknown(let raw) = mr.mergeStatus { Issue.record("unknown merge status \(raw)") }
                    if let pipeline = mr.pipeline, case .unknown(let raw) = pipeline.status { Issue.record("unknown pipeline status \(raw)") }
                    for reviewer in mr.reviewers {
                        if case .unknown(let raw)? = reviewer.reviewState { Issue.record("unknown review state \(raw)") }
                    }
                    #expect(instance.resolve(mr.pipeline?.webURL) == nil || instance.resolve(mr.pipeline?.webURL)?.scheme != nil)
                }
            }
            lists[list] = nodes
            total += nodes.count
            user = user ?? currentUser.user
            version = version ?? response.data?.metadata?.version
        }
        let owner0 = try #require(user)
        let fetched = FetchedMergeRequests(user: owner0, gitLabVersion: version, lists: lists)
        let snapshot = try #require(MergeRequestMapper.snapshot(from: fetched, instance: instance, fetchedAt: .now))
        #expect(snapshot.mergeRequests.count <= total)
        #expect(Set(snapshot.mergeRequests.map(\.id)).count == snapshot.mergeRequests.count)
        #expect(snapshot.gitLabVersion != nil)

        let ownerData = try Data(contentsOf: directory.appending(path: "token-owner.json"))
        let owner = try decoder.decode(GraphQLResponse<TokenOwnerData>.self, from: ownerData)
        #expect(MergeRequestMapper.user(from: owner.data?.currentUser) != nil)

        let lookupFile = directory.appending(path: "lookup.json")
        if let lookupData = try? Data(contentsOf: lookupFile) {
            let lookup = try decoder.decode(GraphQLResponse<MergeRequestStatesData>.self, from: lookupData)
            #expect(lookup.errorList.isEmpty)
            #expect(lookup.data?.entries.isEmpty == false)
            for entry in lookup.data?.entries.values.map({ $0 }) ?? [] {
                #expect(entry.state.map(MergeRequestState.init(rawValue:)).map { if case .unknown = $0 { false } else { true } } ?? false)
            }
        }
    }
}
