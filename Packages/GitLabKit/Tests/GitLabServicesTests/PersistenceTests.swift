import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Snapshot cache")
struct SnapshotCacheTests {
    typealias D = TestData

    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "gitlab-menubar-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func roundTrip() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = FileSnapshotCache(directory: directory)
        let snapshot = D.snapshot([D.mr(1, pipeline: .failed), D.mr(2, roles: .reviewer, author: D.alex)])
        let record = CachedInstanceRecord(snapshot: snapshot, tokenExpiry: TokenExpiryInfo(expiresAt: D.now, checkedAt: D.now),
                                          expiryReminderSentAt: D.now)
        await cache.save(record, for: D.instance.id)
        let loaded = cache.loadAll(instanceIDs: [D.instance.id])
        #expect(loaded[D.instance.id] == record)
        await cache.remove(instanceID: D.instance.id)
        #expect(cache.loadAll(instanceIDs: [D.instance.id]).isEmpty)
    }

    @Test func missingDirectoryIsEmpty() {
        #expect(FileSnapshotCache(directory: tempDirectory()).loadAll(instanceIDs: [D.instance.id]).isEmpty)
    }

    @Test func corruptUnknownAndOrphanedFilesAreRemoved() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cache = FileSnapshotCache(directory: directory)
        let good = UUID(), corrupt = UUID(), future = UUID(), orphan = UUID(), mismatched = UUID()
        await cache.save(CachedInstanceRecord(snapshot: nil, tokenExpiry: nil), for: good)
        await cache.save(CachedInstanceRecord(), for: orphan)
        try Data("{not json".utf8).write(to: directory.appending(path: "\(corrupt.uuidString).json"))
        try Data(#"{"formatVersion": 99, "something": "else"}"#.utf8).write(to: directory.appending(path: "\(future.uuidString).json"))
        // A file whose envelope names another instance.
        try FileManager.default.copyItem(at: directory.appending(path: "\(good.uuidString).json"),
                                         to: directory.appending(path: "\(mismatched.uuidString).json"))
        try Data("junk".utf8).write(to: directory.appending(path: "notes.txt"))

        let loaded = cache.loadAll(instanceIDs: [good, corrupt, future, mismatched])
        #expect(Set(loaded.keys) == [good])
        let remaining = try FileManager.default.contentsOfDirectory(atPath: directory.path()).sorted()
        #expect(remaining == ["\(good.uuidString).json"])
    }

    @Test func snapshotForAnotherInstanceIsDropped() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = FileSnapshotCache(directory: directory)
        let other = UUID()
        await cache.save(CachedInstanceRecord(snapshot: D.snapshot([D.mr(1)])), for: other)
        #expect(cache.loadAll(instanceIDs: [other])[other]?.snapshot == nil)
    }
}

@Suite("Token store")
struct TokenStoreTests {
    @Test func inMemoryStore() async throws {
        let id = UUID()
        let store = InMemoryTokenStore()
        await #expect(throws: GitLabError.tokenUnavailable) { _ = try await store.token(for: id) }
        try await store.setToken("glpat-abc", for: id)
        #expect(try await store.token(for: id) == "glpat-abc")
        await store.setFailing(true, for: id)
        await #expect(throws: GitLabError.tokenUnavailable) { _ = try await store.token(for: id) }
        await store.setFailing(false, for: id)
        await store.deleteToken(for: id)
        await #expect(throws: GitLabError.tokenUnavailable) { _ = try await store.token(for: id) }
    }

    @Test(arguments: [errSecItemNotFound, errSecUserCanceled, errSecAuthFailed, errSecDecode, errSecNoSuchKeychain, OSStatus(-1)])
    func keychainErrorsAreTokenUnavailable(status: OSStatus) {
        #expect(KeychainTokenStore.error(for: status) == .tokenUnavailable)
        #expect(!KeychainTokenStore.describe(status).isEmpty)
    }

    @Test(arguments: [errSecInteractionNotAllowed, errSecNotAvailable])
    func lockedKeychainIsTransient(status: OSStatus) {
        #expect(KeychainTokenStore.error(for: status) == .keychainLocked)
    }
}
