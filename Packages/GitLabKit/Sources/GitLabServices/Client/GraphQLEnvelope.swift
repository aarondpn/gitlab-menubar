import Foundation

/// The GraphQL response envelope: `data` and/or `errors`.
struct GraphQLResponse<Payload: Decodable>: Decodable {
    var data: Payload?
    var errors: [GraphQLError]?

    /// Non-empty `errors`, if any.
    var errorList: [GraphQLError] { errors ?? [] }
}

/// One entry of GraphQL `errors`. Everything is optional; unknown keys are ignored.
struct GraphQLError: Decodable, Hashable, Sendable {
    struct Extensions: Decodable, Hashable, Sendable {
        var code: String?
        var fieldName: String?
        var typeName: String?
    }

    var message: String
    var extensions: Extensions?
    /// Response path of the failing field (`["currentUser", "authoredMergeRequests", "nodes", "3", "headPipeline"]`).
    var path: [String]

    init(message: String, extensions: Extensions? = nil, path: [String] = []) {
        self.message = message
        self.extensions = extensions
        self.path = path
    }

    private enum CodingKeys: String, CodingKey { case message, extensions, path }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = (try? container.decodeIfPresent(String.self, forKey: .message)) ?? ""
        extensions = try? container.decodeIfPresent(Extensions.self, forKey: .extensions)
        path = ((try? container.decodeIfPresent(LossyArray<PathElement>.self, forKey: .path))?.elements ?? []).map(\.value)
    }

    /// The error concerns a field inside one merge request node of `list` (not the list itself).
    func isInsideNode(of list: MergeRequestList) -> Bool {
        nodeIndex(in: list) != nil
    }

    /// Index of the merge request node of `list` the error concerns (`currentUser.<list>.nodes.<i>...`).
    func nodeIndex(in list: MergeRequestList) -> Int? {
        guard path.count >= 4, path[0] == "currentUser", path[1] == list.rawValue, path[2] == "nodes" else { return nil }
        return Int(path[3])
    }

    /// A path element: a field name or a list index.
    private struct PathElement: Decodable, Sendable {
        var value: String

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let int = try? container.decode(Int.self) { value = String(int) } else { value = try container.decode(String.self) }
        }
    }
}

/// Only the `errors` of a body (used to read GraphQL errors from non-2xx responses).
struct GraphQLErrorsOnly: Decodable {
    var errors: [GraphQLError]?
}
