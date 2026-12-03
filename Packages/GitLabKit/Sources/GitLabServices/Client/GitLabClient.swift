import Foundation
import GitLabCore

/// Token metadata from REST (`personal_access_tokens/self`).
struct TokenMetadata: Hashable, Sendable {
    var name: String?
    var scopes: [String]?
    var expiresAt: Date?
}

/// What happened to an MR that disappeared from every open list.
struct MergeRequestStateLookup: Hashable, Sendable {
    var id: String
    var state: MergeRequestState
    /// Who merged it (nil when not merged or unknown).
    var mergeUser: GitLabUser?
}

/// GraphQL + REST client for one instance and token.
///
/// A value type: all state that must outlive a request (unsupported optional fields) lives in
/// the shared `FieldSupport` actor. Its async methods are nonisolated, so requests run on the
/// global concurrent executor, never on the main actor.
struct GitLabClient: Sendable, CustomStringConvertible {
    let instance: GitLabInstance
    let transport: any HTTPTransport
    let fieldSupport: FieldSupport
    private let builder: RequestBuilder

    init(baseURL: URL, token: String, transport: any HTTPTransport, fieldSupport: FieldSupport = FieldSupport()) {
        let instance = GitLabInstance(name: "", baseURL: baseURL)
        self.instance = instance
        self.transport = transport
        self.fieldSupport = fieldSupport
        self.builder = RequestBuilder(instance: instance, token: token)
    }

    /// Never prints the token.
    var description: String { "GitLabClient(<redacted>)" }

    // MARK: Merge requests

    /// Fetches the three lists concurrently (one request each, plus pagination). Fails as a whole
    /// when any list fails: a partial result must never be treated as "these MRs disappeared".
    func fetchMergeRequests() async throws(GitLabError) -> FetchedMergeRequests {
        do {
            return try await withThrowingTaskGroup(of: (MergeRequestList, FetchedList).self) { group in
                for list in MergeRequestList.allCases {
                    group.addTask { (list, try await self.fetchList(list)) }
                }
                var lists: [MergeRequestList: [MergeRequestDTO]] = [:]
                var truncated: Set<MergeRequestList> = []
                var completeness = FetchCompleteness()
                var user: UserDTO?
                var version: String?
                for try await (list, fetched) in group {
                    lists[list] = fetched.nodes
                    if fetched.truncated { truncated.insert(list) }
                    completeness.formUnion(fetched.completeness)
                    user = user ?? fetched.user
                    version = version ?? fetched.version
                }
                guard let user else { throw GitLabError.unauthorized }
                completeness.incompleteLists.formUnion(truncated)
                return FetchedMergeRequests(user: user, gitLabVersion: version, lists: lists, truncatedLists: truncated,
                                            completeness: completeness)
            }
        } catch {
            throw ErrorMapping.error(forTransportError: error)
        }
    }

    struct FetchedList: Sendable {
        var nodes: [MergeRequestDTO]
        var user: UserDTO
        var version: String?
        var truncated: Bool
        /// Missing or partial merge requests of this list (see `FetchCompleteness`).
        var completeness = FetchCompleteness()
    }

    /// All pages of one list, capped at `GraphQLQueries.maxMergeRequestsPerList`.
    func fetchList(_ list: MergeRequestList) async throws(GitLabError) -> FetchedList {
        let cap = GraphQLQueries.maxMergeRequestsPerList
        var nodes: [MergeRequestDTO] = []
        var cursor: String?
        var user: UserDTO?
        var version: String?
        var truncated = false
        var completeness = FetchCompleteness()
        var pages = 0
        // Hard stop even if a server keeps returning hasNextPage (cap / page size + 1 pages).
        for _ in 0...(cap / GraphQLQueries.pageSize) {
            let page = try await fetchPage(list, after: cursor)
            pages += 1
            user = user ?? page.currentUser.user
            version = version ?? page.version
            let connection = page.currentUser.connection(for: list)
            let pageNodes = connection?.nodes
            nodes += pageNodes?.elements ?? []
            // Nodes GitLab returned as null or that failed to decode: merge requests are missing.
            if (pageNodes?.skipped ?? 0) > 0 { completeness.incompleteLists.insert(list) }
            // Errors inside single nodes: that MR's data is partial (or the MR is missing).
            for index in page.erroredNodeIndexes {
                if let id = pageNodes?.element(atPosition: index)?.id, !id.isEmpty {
                    completeness.partialIDs.insert(id)
                } else {
                    completeness.incompleteLists.insert(list)
                }
            }
            if nodes.count >= cap {
                truncated = nodes.count > cap || connection?.pageInfo?.hasNextPage == true
                nodes = Array(nodes.prefix(cap))
                break
            }
            guard connection?.pageInfo?.hasNextPage == true,
                  let next = connection?.pageInfo?.endCursor, !next.isEmpty, next != cursor
            else { break }
            cursor = next
        }
        guard let user else { throw .unauthorized }
        if truncated {
            completeness.incompleteLists.insert(list)
            Log.client.info("List \(list.rawValue, privacy: .public) capped at \(cap) merge requests")
        }
        if pages > 1 { completeness.pagedLists.insert(list) }
        return FetchedList(nodes: nodes, user: user, version: version, truncated: truncated, completeness: completeness)
    }

    private struct Page {
        var currentUser: CurrentUserDTO
        var version: String?
        /// Indexes (in this page's `nodes`) of merge requests GitLab reported errors for.
        var erroredNodeIndexes: Set<Int> = []
    }

    /// One page, with the optional-field fallback.
    private func fetchPage(_ list: MergeRequestList, after cursor: String?) async throws(GitLabError) -> Page {
        var variables: [String: GraphQLVariable] = [:]
        if let cursor { variables["after"] = .string(cursor) }
        for _ in 0...OptionalField.allCases.count {
            let omitted = await fieldSupport.unsupported
            let query = GraphQLQueries.mergeRequestList(list, omitting: omitted)
            let response = try await graphQL(MergeRequestListData.self, query: query, variables: variables)
            let errors = response.errorList
            if !errors.isEmpty {
                if let missing = OptionalField.undefinedFields(in: errors), !missing.isSubset(of: omitted) {
                    await fieldSupport.markUnsupported(missing)
                    continue
                }
                // A resolver failing inside single MR nodes (GitLab then returns those nodes as null)
                // must not fail the whole instance forever. The list itself must be intact.
                if let currentUser = response.data?.currentUser, currentUser.connection(for: list) != nil,
                   errors.allSatisfy({ $0.isInsideNode(of: list) }) {
                    Log.client.notice("Ignored \(errors.count) GraphQL error(s) inside merge request nodes")
                    return Page(currentUser: currentUser, version: response.data?.metadata?.version,
                                erroredNodeIndexes: Set(errors.compactMap { $0.nodeIndex(in: list) }))
                }
                throw ErrorMapping.error(forGraphQLErrors: errors)
            }
            // A null currentUser means the request was treated as anonymous: the token isn't accepted.
            guard let currentUser = response.data?.currentUser else { throw .unauthorized }
            return Page(currentUser: currentUser, version: response.data?.metadata?.version)
        }
        throw .graphQL(messages: ["The server rejected the merge request query."])
    }

    // MARK: Token

    /// Token owner + version (GraphQL) and scopes + expiry (REST, optional) concurrently.
    func validate() async throws(GitLabError) -> TokenValidation {
        async let metadata = tokenMetadata()
        let owner: (user: GitLabUser, version: String?)
        do {
            owner = try await tokenOwner()
        } catch {
            _ = await metadata
            throw error
        }
        let meta = await metadata
        return TokenValidation(user: owner.user, gitLabVersion: owner.version, scopes: meta?.scopes,
                               expiresAt: meta?.expiresAt, tokenName: meta?.name)
    }

    /// The token owner and the GitLab version.
    func tokenOwner() async throws(GitLabError) -> (user: GitLabUser, version: String?) {
        let response = try await graphQL(TokenOwnerData.self, query: GraphQLQueries.tokenOwner)
        if !response.errorList.isEmpty { throw ErrorMapping.error(forGraphQLErrors: response.errorList) }
        guard let user = MergeRequestMapper.user(from: response.data?.currentUser) else { throw .unauthorized }
        return (user, MergeRequestMapper.nonEmpty(response.data?.metadata?.version))
    }

    /// Scopes and expiry of a personal access token. Nil when unknown: the endpoint failed, the
    /// token is not a personal access token, or the answer was unreadable. Never throws.
    func tokenMetadata() async -> TokenMetadata? {
        let request = builder.rest(path: "personal_access_tokens/self")
        do {
            let (data, response) = try await transport.send(request)
            guard (200..<300).contains(response.statusCode) else {
                Log.client.info("Token metadata unavailable (HTTP \(response.statusCode))")
                return nil
            }
            let dto = try JSONDecoder().decode(PersonalAccessTokenDTO.self, from: data)
            return TokenMetadata(name: MergeRequestMapper.nonEmpty(dto.name), scopes: dto.scopes, expiresAt: DateParsing.day(dto.expiresAt))
        } catch {
            Log.client.info("Token metadata unavailable: \(ErrorMapping.error(forTransportError: error).title, privacy: .public)")
            return nil
        }
    }

    // MARK: Disappeared merge requests

    /// Current state of the given MRs (merged / closed / still open). Unknown or inaccessible ids
    /// are missing from the result.
    func lookupStates(ids: [String]) async throws(GitLabError) -> [String: MergeRequestStateLookup] {
        let safe = ids.filter(GraphQLQueries.isMergeRequestGlobalID)
        var result: [String: MergeRequestStateLookup] = [:]
        var start = 0
        while start < safe.count {
            let chunk = Array(safe[start..<min(start + GraphQLQueries.lookupChunkSize, safe.count)])
            start += chunk.count
            guard let query = GraphQLQueries.mergeRequestStates(ids: chunk) else { continue }
            let response = try await graphQL(MergeRequestStatesData.self, query: query)
            if !response.errorList.isEmpty, response.data == nil {
                throw ErrorMapping.error(forGraphQLErrors: response.errorList)
            }
            for entry in response.data?.entries.values.map({ $0 }) ?? [] {
                guard let id = entry.id, let state = MergeRequestMapper.nonEmpty(entry.state) else { continue }
                result[id] = MergeRequestStateLookup(id: id, state: MergeRequestState(rawValue: state),
                                                     mergeUser: MergeRequestMapper.user(from: entry.mergeUser))
            }
        }
        return result
    }

    // MARK: Transport

    /// Sends a GraphQL request and decodes the envelope. HTTP failures are mapped to errors;
    /// GraphQL `errors` are returned for the caller to interpret (fallback, messages).
    func graphQL<Payload: Decodable>(_ type: Payload.Type, query: String, variables: [String: GraphQLVariable] = [:]) async throws(GitLabError) -> GraphQLResponse<Payload> {
        let request = builder.graphQL(query: query, variables: variables)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
            try Task.checkCancellation()
        } catch {
            throw ErrorMapping.error(forTransportError: error)
        }
        let status = response.statusCode
        guard (200..<300).contains(status) else {
            // GraphQL validation errors may come with 400/422 and a normal error envelope.
            if status == 400 || status == 422,
               let body = try? JSONDecoder().decode(GraphQLErrorsOnly.self, from: data),
               let errors = body.errors, !errors.isEmpty {
                return GraphQLResponse(data: nil, errors: errors)
            }
            Log.client.info("GraphQL request failed with HTTP \(status)")
            throw ErrorMapping.error(forStatus: status, headers: response.allHeaderFields, body: data)
        }
        do {
            return try JSONDecoder().decode(GraphQLResponse<Payload>.self, from: data)
        } catch {
            Log.client.error("GraphQL response could not be decoded")
            throw .decoding(detail: Self.describe(error))
        }
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return "Invalid response" }
        switch error {
        case .dataCorrupted(let context): return "Not JSON or corrupted at \(path(context))"
        case .keyNotFound(let key, let context): return "Missing \(key.stringValue) at \(path(context))"
        case .typeMismatch(_, let context): return "Unexpected type at \(path(context))"
        case .valueNotFound(_, let context): return "Unexpected null at \(path(context))"
        @unknown default: return "Invalid response"
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        let path = context.codingPath.map(\.stringValue).joined(separator: ".")
        return path.isEmpty ? "the top level" : path
    }
}
