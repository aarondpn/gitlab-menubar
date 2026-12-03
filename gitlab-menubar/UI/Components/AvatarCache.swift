import AppKit
import GitLabCore

/// In-memory avatar cache with a credential-free loader.
///
/// Avatars may live on other hosts (gravatar mirrors), so requests go through an ephemeral
/// session that has no cookies, no credential storage and refuses every authentication
/// challenge. The access token is never involved. Only URLs that pass `LinkPolicy.isWebURL` are
/// fetched; downloads are capped in time (20 s) and size (`maxBytes`, checked against
/// Content-Length and while streaming). Failures are remembered for 10 minutes so a 200-row list
/// doesn't hammer an unreachable host.
final class AvatarCache {
    static let shared = AvatarCache()

    private let images = NSCache<NSURL, NSImage>()
    private var failures: [URL: Date] = [:]
    private var inFlight: [URL: Task<Data?, Never>] = [:]
    private let session: URLSession
    /// Largest avatar accepted.
    nonisolated static let maxBytes = 4_000_000

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration, delegate: CredentialRefusingDelegate(), delegateQueue: nil)
        images.countLimit = 400
    }

    /// The image if it is already in memory.
    func cachedImage(for url: URL) -> NSImage? {
        images.object(forKey: url as NSURL)
    }

    /// Loads (or returns the cached) avatar; nil on any failure.
    func image(for url: URL) async -> NSImage? {
        if let cached = cachedImage(for: url) { return cached }
        if let failedAt = failures[url], Date.now.timeIntervalSince(failedAt) < 600 { return nil }
        guard LinkPolicy.isWebURL(url) else { return nil }

        let task: Task<Data?, Never>
        if let existing = inFlight[url] {
            task = existing
        } else {
            let session = self.session
            task = Task { await Self.download(url, session: session) }
            inFlight[url] = task
        }
        let data = await task.value
        inFlight[url] = nil
        if let cached = cachedImage(for: url) { return cached }
        guard let data, let image = NSImage(data: data), image.isValid else {
            failures[url] = .now
            return nil
        }
        images.setObject(image, forKey: url as NSURL)
        return image
    }

    private nonisolated static func download(_ url: URL, session: URLSession) async -> Data? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (bytes, response) = try? await session.bytes(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              response.expectedContentLength <= Int64(maxBytes)
        else {
            bytes.task.cancel()
            return nil
        }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes {
                    bytes.task.cancel()
                    return nil
                }
            }
        } catch {
            return nil
        }
        return data.isEmpty ? nil : data
    }
}

/// Answers every authentication challenge except server trust with "cancel", so no credential
/// can ever be sent along with an avatar request.
private nonisolated final class CredentialRefusingDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            return (.performDefaultHandling, nil)
        }
        return (.cancelAuthenticationChallenge, nil)
    }
}
