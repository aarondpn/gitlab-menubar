import Foundation
import Synchronization
@testable import GitLabServices

/// `HTTPTransport` that hands requests to a closure and records them. Never touches the network.
final class FakeTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private let handler: Mutex<Handler>
    private let recorded = Mutex<[URLRequest]>([])

    init(_ handler: @escaping Handler) {
        self.handler = Mutex(handler)
    }

    /// A transport that answers every request with `status` and `body`.
    convenience init(status: Int, body: String = "{}", headers: [String: String] = [:]) {
        self.init { request in
            (Data(body.utf8), HTTPURLResponse.make(request, status: status, headers: headers))
        }
    }

    func setHandler(_ handler: @escaping Handler) {
        self.handler.withLock { $0 = handler }
    }

    var requests: [URLRequest] { recorded.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        recorded.withLock { $0.append(request) }
        let handler = self.handler.withLock { $0 }
        return try await handler(request)
    }
}

extension HTTPURLResponse {
    static func make(_ request: URLRequest, status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        let url = request.url ?? URL(string: "https://gitlab.example.com")!
        return HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
}

extension URLRequest {
    /// The GraphQL document in the JSON body.
    var graphQLQuery: String? {
        guard let body = httpBody, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        return json["query"] as? String
    }

    /// GraphQL variables in the JSON body.
    var graphQLVariables: [String: Any] {
        guard let body = httpBody, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
        return json["variables"] as? [String: Any] ?? [:]
    }
}
