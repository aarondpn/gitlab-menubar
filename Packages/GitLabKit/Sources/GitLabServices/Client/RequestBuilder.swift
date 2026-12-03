import Foundation
import GitLabCore

/// Builds the HTTP requests for one instance. Pure and unit-tested.
///
/// The token is attached ONLY when the request URL has the instance's own origin
/// (`GitLabInstance.isOwnOrigin`); any other URL gets no `Authorization` header.
struct RequestBuilder: Sendable {
    /// The instance whose origin may receive the token (only `baseURL` matters).
    let instance: GitLabInstance
    let token: String
    var userAgent: String = AppIdentity.userAgent
    var timeout: TimeInterval = URLSessionTransport.requestTimeout

    /// `POST <base>/api/graphql` with a JSON body `{"query": ..., "variables": ...}`.
    func graphQL(query: String, variables: [String: GraphQLVariable] = [:]) -> URLRequest {
        var request = request(for: instance.graphQLURL, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = GraphQLRequestBody(query: query, variables: variables.isEmpty ? nil : variables)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        request.httpBody = try? encoder.encode(body)
        return request
    }

    /// `GET <base>/api/v4/<path>`.
    func rest(path: String) -> URLRequest {
        request(for: instance.restAPIURL.appending(path: path), method: "GET")
    }

    /// Common headers and settings. Every request of the app is built here, so this is the one
    /// place that decides whether the token is attached.
    func request(for url: URL, method: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if instance.isOwnOrigin(url), !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        return request
    }
}

/// A GraphQL variable value (only what the app needs).
enum GraphQLVariable: Encodable, Hashable, Sendable {
    case string(String)
    case null

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

struct GraphQLRequestBody: Encodable {
    var query: String
    var variables: [String: GraphQLVariable]?
}
