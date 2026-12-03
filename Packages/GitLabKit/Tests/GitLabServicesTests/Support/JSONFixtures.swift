import Foundation

/// Hand-written, invented responses in the exact shape of the GitLab GraphQL API
/// (gitlab.example.com, invented people and projects).
enum JSONFixtures {
    /// A full node with every field set, relative pipeline path, iid as string.
    static let fullNode = #"""
    {
      "id": "gid://gitlab/MergeRequest/4711", "iid": "42", "title": "Add rate limiting to the token endpoint",
      "webUrl": "https://gitlab.example.com/platform/api-gateway/-/merge_requests/42", "reference": "!42",
      "draft": false, "state": "opened", "createdAt": "2026-11-28T08:00:00Z", "updatedAt": "2026-11-30T10:15:30.123+01:00",
      "sourceBranch": "feature/rate-limit", "targetBranch": "main", "conflicts": false, "shouldBeRebased": true,
      "detailedMergeStatus": "NEED_REBASE", "approved": false, "approvalsRequired": 2, "approvalsLeft": 1,
      "autoMergeEnabled": false, "userNotesCount": 7, "resolvableDiscussionsCount": 4, "resolvedDiscussionsCount": 1,
      "project": { "name": "api-gateway", "fullPath": "platform/api-gateway", "nameWithNamespace": "Platform / API Gateway",
                   "webUrl": "https://gitlab.example.com/platform/api-gateway" },
      "author": { "id": "gid://gitlab/User/2", "username": "alex.kim", "name": "Alex Kim", "avatarUrl": "/uploads/-/system/user/avatar/2/avatar.png" },
      "assignees": { "nodes": [ { "id": "gid://gitlab/User/2", "username": "alex.kim", "name": "Alex Kim", "avatarUrl": null } ] },
      "reviewers": { "nodes": [
        { "id": "gid://gitlab/User/1", "username": "sam.rivera", "name": "Sam Rivera", "avatarUrl": "https://avatars.example.net/1.png",
          "mergeRequestInteraction": { "reviewState": "REVIEW_STARTED", "approved": false } },
        { "id": "gid://gitlab/User/3", "username": "mia.chen", "name": "Mia Chen", "avatarUrl": null,
          "mergeRequestInteraction": { "reviewState": "SOMETHING_NEW", "approved": true } }
      ] },
      "approvedBy": { "nodes": [ { "id": "gid://gitlab/User/3", "username": "mia.chen", "name": "Mia Chen", "avatarUrl": null } ] },
      "headPipeline": { "id": "gid://gitlab/Ci::Pipeline/9001", "status": "FAILED", "path": "/platform/api-gateway/-/pipelines/9001",
                        "failedJobsCount": 2, "detailedStatus": { "label": "failed" } },
      "labels": { "nodes": [ { "title": "backend", "color": "#1f75cb" }, { "title": null, "color": "#000000" } ] }
    }
    """#

    /// Everything nullable is null; counts missing; unknown enum values.
    static let nullHeavyNode = #"""
    {
      "id": "gid://gitlab/MergeRequest/5", "iid": 5, "title": null, "webUrl": null, "reference": null,
      "draft": null, "state": "some_future_state", "createdAt": null, "updatedAt": "garbage",
      "sourceBranch": null, "targetBranch": null, "conflicts": null, "shouldBeRebased": null,
      "detailedMergeStatus": "BRAND_NEW_STATUS", "approved": null,
      "project": { "name": null, "fullPath": "group/sub/tools", "nameWithNamespace": null, "webUrl": "/group/sub/tools" },
      "author": null,
      "assignees": null,
      "reviewers": { "nodes": [ null, { "id": null, "username": null }, { "id": "gid://gitlab/User/9", "username": "ghost", "mergeRequestInteraction": null } ] },
      "approvedBy": { "nodes": null },
      "headPipeline": { "id": null, "status": null, "path": null, "failedJobsCount": null, "detailedStatus": null },
      "labels": null
    }
    """#

    static func listResponse(list: String, nodes: [String], hasNextPage: Bool = false, endCursor: String? = nil) -> Data {
        let cursor = endCursor.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"data":{"metadata":{"version":"17.9.1"},"currentUser":{"id":"gid://gitlab/User/1","username":"sam.rivera","name":"Sam Rivera",
        "avatarUrl":"/uploads/-/system/user/avatar/1/avatar.png",
        "\(list)":{"pageInfo":{"hasNextPage":\(hasNextPage),"endCursor":\(cursor)},"nodes":[\(nodes.joined(separator: ","))]}}}}
        """
        return Data(json.utf8)
    }
}
