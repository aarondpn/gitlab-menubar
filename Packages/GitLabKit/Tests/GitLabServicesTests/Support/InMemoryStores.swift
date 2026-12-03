import Foundation
import GitLabCore
import Synchronization
@testable import GitLabServices

/// In-memory `TokenStore` for tests.
actor InMemoryTokenStore: TokenStore {
    private var tokens: [UUID: String]
    /// Instances whose read should fail (simulates a denied Keychain prompt).
    private var failing: Set<UUID> = []
    /// Number of `token(for:)` calls per instance.
    private(set) var readCounts: [UUID: Int] = [:]

    init(tokens: [UUID: String] = [:]) {
        self.tokens = tokens
    }

    func token(for instanceID: UUID) async throws(GitLabError) -> String {
        readCounts[instanceID, default: 0] += 1
        guard !failing.contains(instanceID), let token = tokens[instanceID] else { throw .tokenUnavailable }
        return token
    }

    func setToken(_ token: String, for instanceID: UUID) async throws(GitLabError) {
        tokens[instanceID] = token
        failing.remove(instanceID)
    }

    func deleteToken(for instanceID: UUID) async {
        tokens[instanceID] = nil
    }

    func resetFailures() async {}

    /// Test helper: make reads of `instanceID` fail.
    func setFailing(_ isFailing: Bool, for instanceID: UUID) {
        if isFailing { failing.insert(instanceID) } else { failing.remove(instanceID) }
    }

    /// Test helper: the stored token, without counting a read.
    func storedToken(for instanceID: UUID) -> String? { tokens[instanceID] }
}

/// In-memory `SnapshotCaching` for tests.
final class InMemorySnapshotCache: SnapshotCaching {
    private let records: Mutex<[UUID: CachedInstanceRecord]>

    init(records: [UUID: CachedInstanceRecord] = [:]) {
        self.records = Mutex(records)
    }

    func loadAll(instanceIDs: Set<UUID>) -> [UUID: CachedInstanceRecord] {
        records.withLock { $0.filter { instanceIDs.contains($0.key) } }
    }

    func save(_ record: CachedInstanceRecord, for instanceID: UUID) async {
        records.withLock { $0[instanceID] = record }
    }

    func remove(instanceID: UUID) async {
        records.withLock { $0[instanceID] = nil }
    }

    func record(for instanceID: UUID) -> CachedInstanceRecord? {
        records.withLock { $0[instanceID] }
    }
}
