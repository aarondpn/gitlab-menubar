import Foundation

// Decodable mirrors of the GraphQL payloads. Every field is optional: the schema allows nulls in
// many places (deleted authors, projects without access, missing pipelines) and fields can be
// absent on older servers. Mapping to core models (with defaults) happens in `MergeRequestMapper`.

/// `data` of a merge request list query.
struct MergeRequestListData: Decodable {
    var metadata: MetadataDTO?
    var currentUser: CurrentUserDTO?
}

/// `data` of the token owner query.
struct TokenOwnerData: Decodable {
    var metadata: MetadataDTO?
    var currentUser: UserDTO?
}

struct MetadataDTO: Decodable, Hashable, Sendable {
    var version: String?
}

struct CurrentUserDTO: Decodable {
    var id: String?
    var username: String?
    var name: String?
    var avatarUrl: String?
    var authoredMergeRequests: MergeRequestConnectionDTO?
    var assignedMergeRequests: MergeRequestConnectionDTO?
    var reviewRequestedMergeRequests: MergeRequestConnectionDTO?

    var user: UserDTO { UserDTO(id: id, username: username, name: name, avatarUrl: avatarUrl) }

    func connection(for list: MergeRequestList) -> MergeRequestConnectionDTO? {
        switch list {
        case .authored: authoredMergeRequests
        case .assigned: assignedMergeRequests
        case .reviewRequested: reviewRequestedMergeRequests
        }
    }
}

struct MergeRequestConnectionDTO: Decodable {
    var pageInfo: PageInfoDTO?
    var nodes: LossyArray<MergeRequestDTO>?
}

struct PageInfoDTO: Decodable, Hashable, Sendable {
    var hasNextPage: Bool?
    var endCursor: String?
}

struct UserDTO: Decodable, Hashable, Sendable {
    var id: String?
    var username: String?
    var name: String?
    var avatarUrl: String?
}

struct ReviewerDTO: Decodable, Hashable, Sendable {
    struct Interaction: Decodable, Hashable, Sendable {
        var reviewState: String?
        var approved: Bool?
    }

    var id: String?
    var username: String?
    var name: String?
    var avatarUrl: String?
    var mergeRequestInteraction: Interaction?

    var user: UserDTO { UserDTO(id: id, username: username, name: name, avatarUrl: avatarUrl) }
}

struct NodesDTO<Node: Decodable & Sendable>: Decodable, Sendable {
    var nodes: LossyArray<Node>?
    var elements: [Node] { nodes?.elements ?? [] }
}

struct ProjectDTO: Decodable, Hashable, Sendable {
    var name: String?
    var fullPath: String?
    var nameWithNamespace: String?
    var webUrl: String?
}

struct PipelineDTO: Decodable, Hashable, Sendable {
    struct DetailedStatus: Decodable, Hashable, Sendable {
        var label: String?
    }

    var id: String?
    var status: String?
    var path: String?
    var failedJobsCount: LenientInt?
    var detailedStatus: DetailedStatus?
}

struct LabelDTO: Decodable, Hashable, Sendable {
    var title: String?
    var color: String?
}

struct MergeRequestDTO: Decodable, Sendable {
    var id: String?
    var iid: LenientInt?
    var title: String?
    var webUrl: String?
    var reference: String?
    var draft: Bool?
    var state: String?
    var createdAt: String?
    var updatedAt: String?
    var sourceBranch: String?
    var targetBranch: String?
    var conflicts: Bool?
    var shouldBeRebased: Bool?
    var detailedMergeStatus: String?
    var approved: Bool?
    var approvalsRequired: LenientInt?
    var approvalsLeft: LenientInt?
    var autoMergeEnabled: Bool?
    var userNotesCount: LenientInt?
    var resolvableDiscussionsCount: LenientInt?
    var resolvedDiscussionsCount: LenientInt?
    var project: ProjectDTO?
    var author: UserDTO?
    var assignees: NodesDTO<UserDTO>?
    var reviewers: NodesDTO<ReviewerDTO>?
    var approvedBy: NodesDTO<UserDTO>?
    var headPipeline: PipelineDTO?
    var labels: NodesDTO<LabelDTO>?
}

/// One aliased entry of the state lookup.
struct MergeRequestStateDTO: Decodable, Hashable, Sendable {
    var id: String?
    var state: String?
    var mergeUser: UserDTO?
}

/// `data` of the state lookup: `{ "m0": {...} | null, ... }`.
struct MergeRequestStatesData: Decodable {
    var entries: [String: MergeRequestStateDTO]

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var entries: [String: MergeRequestStateDTO] = [:]
        for key in container.allKeys {
            if let value = try? container.decodeIfPresent(MergeRequestStateDTO.self, forKey: key) {
                entries[key.stringValue] = value
            }
        }
        self.entries = entries
    }
}

// MARK: - Lenient building blocks

/// An integer that may arrive as a JSON number or a numeric string (GraphQL `iid` is a string).
struct LenientInt: Decodable, Hashable, Sendable {
    var value: Int

    init(_ value: Int) { self.value = value }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let int = try? container.decode(Int.self) {
            value = int
        } else if let double = try? container.decode(Double.self), double.isFinite, abs(double) < 1e15 {
            value = Int(double)
        } else if let string = try? container.decode(String.self), let int = Int(string.trimmingCharacters(in: .whitespaces)) {
            value = int
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an integer")
        }
    }
}

/// An array that skips elements that are null or fail to decode instead of failing as a whole.
struct LossyArray<Element: Decodable & Sendable>: Decodable, Sendable {
    var elements: [Element]
    /// Elements that were skipped.
    var skipped: Int
    /// Index in the JSON array of each element of `elements` (to match GraphQL error paths).
    var positions: [Int]

    init(_ elements: [Element], skipped: Int = 0) {
        self.elements = elements
        self.skipped = skipped
        positions = Array(elements.indices)
    }

    private struct Skip: Decodable {}

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        var positions: [Int] = []
        var skipped = 0
        var index = 0
        while !container.isAtEnd {
            defer { index += 1 }
            if (try? container.decodeNil()) == true { skipped += 1; continue }
            if let element = try? container.decode(Element.self) {
                elements.append(element)
                positions.append(index)
            } else {
                skipped += 1
                // Consume the broken element so decoding can continue.
                if (try? container.decode(Skip.self)) == nil { break }
            }
        }
        self.elements = elements
        self.skipped = skipped
        self.positions = positions
    }

    /// The element that was at `index` in the JSON array, nil if it was null or skipped.
    func element(atPosition index: Int) -> Element? {
        positions.firstIndex(of: index).map { elements[$0] }
    }
}

/// REST `GET /api/v4/personal_access_tokens/self`.
struct PersonalAccessTokenDTO: Decodable, Hashable, Sendable {
    var name: String?
    var scopes: [String]?
    var expiresAt: String?
    var active: Bool?
    var revoked: Bool?

    private enum CodingKeys: String, CodingKey {
        case name, scopes, active, revoked
        case expiresAt = "expires_at"
    }
}
