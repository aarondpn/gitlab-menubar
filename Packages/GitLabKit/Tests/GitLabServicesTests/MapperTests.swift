import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Mapping DTOs to core models")
struct MapperTests {
    let instance = GitLabInstance(name: "Prefixed", baseURL: URL(string: "https://gitlab.example.com/gitlab")!)
    let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)

    private func decode(_ node: String) throws -> MergeRequestDTO {
        try JSONDecoder().decode(MergeRequestDTO.self, from: Data(node.utf8))
    }

    @Test func fullNode() throws {
        let mr = try #require(MergeRequestMapper.mergeRequest(from: try decode(JSONFixtures.fullNode), role: .reviewer, instance: instance, fetchedAt: fetchedAt))
        #expect(mr.id == "gid://gitlab/MergeRequest/4711")
        #expect(mr.iid == 42)
        #expect(mr.reference == "!42")
        #expect(mr.instanceID == instance.id)
        #expect(mr.webURL.absoluteString == "https://gitlab.example.com/platform/api-gateway/-/merge_requests/42")
        #expect(mr.createdAt == DateParsing.timestamp("2026-11-28T08:00:00Z"))
        #expect(mr.updatedAt == DateParsing.timestamp("2026-11-30T09:15:30.123Z"))
        #expect(mr.needsRebase && !mr.hasConflicts)
        #expect(mr.mergeStatus == .needRebase)
        #expect(mr.approvalsRequired == 2 && mr.approvalsLeft == 1)
        #expect(mr.unresolvedThreads == 3)
        #expect(mr.userNotesCount == 7)
        #expect(mr.author.username == "alex.kim")
        #expect(mr.author.avatarURL?.absoluteString == "/uploads/-/system/user/avatar/2/avatar.png")
        #expect(mr.assignees.map(\.username) == ["alex.kim"])
        #expect(mr.reviewers.count == 2)
        #expect(mr.reviewers[0].reviewState == .reviewStarted)
        #expect(mr.reviewers[1].reviewState == .unknown("SOMETHING_NEW") && mr.reviewers[1].approved)
        #expect(mr.approvedBy.map(\.username) == ["mia.chen"])
        let pipeline = try #require(mr.pipeline)
        #expect(pipeline.status == .failed && pipeline.failedJobsCount == 2 && pipeline.label == "failed")
        #expect(pipeline.webURL?.absoluteString == "/platform/api-gateway/-/pipelines/9001")
        #expect(instance.resolve(pipeline.webURL)?.absoluteString == "https://gitlab.example.com/gitlab/platform/api-gateway/-/pipelines/9001")
        #expect(mr.labels == [MergeRequestLabel(title: "backend", color: "#1f75cb")])
        #expect(mr.roles == .reviewer)
        #expect(mr.project.nameWithNamespace == "Platform / API Gateway")
    }

    @Test func nullHeavyNodeUsesDefaults() throws {
        let mr = try #require(MergeRequestMapper.mergeRequest(from: try decode(JSONFixtures.nullHeavyNode), role: .author, instance: instance, fetchedAt: fetchedAt))
        #expect(mr.iid == 5)
        #expect(mr.reference == "!5")
        #expect(mr.title == "")
        // No webUrl: derived from the (relative, resolved) project URL.
        #expect(mr.webURL.absoluteString == "https://gitlab.example.com/gitlab/group/sub/tools/-/merge_requests/5")
        #expect(mr.state == .unknown("some_future_state"))
        #expect(mr.createdAt == fetchedAt && mr.updatedAt == fetchedAt)
        #expect(mr.mergeStatus == .unknown("BRAND_NEW_STATUS"))
        #expect(mr.project.name == "tools" && mr.project.nameWithNamespace == "tools")
        #expect(mr.author == MergeRequestMapper.unknownUser)
        #expect(mr.assignees.isEmpty && mr.approvedBy.isEmpty && mr.labels.isEmpty)
        #expect(mr.reviewers.map(\.user.username) == ["ghost"])
        #expect(mr.reviewers.first?.reviewState == nil)
        #expect(mr.pipeline?.status == .unknown("UNKNOWN"))
        #expect(mr.pipeline?.webURL == nil)
        #expect(!mr.draft && !mr.conflicts && !mr.approved)
        #expect(mr.userNotesCount == 0 && mr.resolvableThreads == 0)
        #expect(mr.approvalsRequired == nil)
    }

    @Test func nodeWithoutIdOrURLIsDropped() throws {
        let noID = try decode(#"{"id": null, "webUrl": "https://gitlab.example.com/x/-/merge_requests/1"}"#)
        #expect(MergeRequestMapper.mergeRequest(from: noID, role: .author, instance: instance, fetchedAt: fetchedAt) == nil)
        let noURL = try decode(#"{"id": "gid://gitlab/MergeRequest/1", "iid": "1", "project": null}"#)
        #expect(MergeRequestMapper.mergeRequest(from: noURL, role: .author, instance: instance, fetchedAt: fetchedAt) == nil)
    }

    @Test func brokenNodesAreSkippedNotFatal() throws {
        let data = JSONFixtures.listResponse(list: "authoredMergeRequests",
                                             nodes: [JSONFixtures.fullNode, #"{"id": 12, "iid": {"x": 1}}"#, "null", JSONFixtures.nullHeavyNode])
        let response = try JSONDecoder().decode(GraphQLResponse<MergeRequestListData>.self, from: data)
        let connection = try #require(response.data?.currentUser?.authoredMergeRequests)
        #expect(connection.nodes?.elements.count == 2)
        #expect(connection.nodes?.skipped == 2)
    }

    @Test func lenientInt() throws {
        struct Box: Decodable { var value: LenientInt }
        for (json, expected) in [(#"{"value": 3}"#, 3), (#"{"value": "17"}"#, 17), (#"{"value": 4.0}"#, 4)] {
            #expect(try JSONDecoder().decode(Box.self, from: Data(json.utf8)).value.value == expected)
        }
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Box.self, from: Data(#"{"value": "x"}"#.utf8)) }
    }

    @Test func rolesAreMergedIntoOneEntry() throws {
        let node = JSONFixtures.fullNode
        let fetched = FetchedMergeRequests(
            user: UserDTO(id: "gid://gitlab/User/1", username: "sam.rivera", name: "Sam Rivera", avatarUrl: nil),
            gitLabVersion: "17.9.1",
            lists: [.authored: [try decode(node)], .assigned: [try decode(node)], .reviewRequested: [try decode(node), try decode(JSONFixtures.nullHeavyNode)]]
        )
        let snapshot = try #require(MergeRequestMapper.snapshot(from: fetched, instance: instance, fetchedAt: fetchedAt))
        #expect(snapshot.mergeRequests.count == 2)
        #expect(snapshot.mergeRequests.first?.roles == [.author, .assignee, .reviewer])
        #expect(snapshot.mergeRequests.last?.roles == .reviewer)
        #expect(snapshot.user.username == "sam.rivera")
        #expect(snapshot.gitLabVersion == "17.9.1")
        #expect(snapshot.fetchedAt == fetchedAt)
    }

    @Test func snapshotNeedsAUser() {
        let fetched = FetchedMergeRequests(user: UserDTO(), gitLabVersion: nil, lists: [:])
        #expect(MergeRequestMapper.snapshot(from: fetched, instance: instance, fetchedAt: fetchedAt) == nil)
    }

    @Test func dates() {
        #expect(DateParsing.timestamp("2026-12-02T09:02:37Z") == Date(timeIntervalSince1970: 1_796_202_157))
        #expect(DateParsing.timestamp("2026-12-02T10:02:37+01:00") == Date(timeIntervalSince1970: 1_796_202_157))
        #expect(DateParsing.timestamp("2026-12-02T09:02:37.500Z") == Date(timeIntervalSince1970: 1_796_202_157.5))
        #expect(DateParsing.timestamp("nope") == nil)
        #expect(DateParsing.timestamp(nil) == nil)
        #expect(DateParsing.day("2026-12-31") == Date(timeIntervalSince1970: 1_798_675_200))
        #expect(DateParsing.day("") == nil)
    }
}
