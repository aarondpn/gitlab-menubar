import Foundation
import GitLabCore

/// What is persisted per instance between launches.
struct CachedInstanceRecord: Codable, Hashable, Sendable {
    /// The last successful snapshot (shown instantly at launch and used as the diff baseline,
    /// so a relaunch never re-notifies).
    var snapshot: InstanceSnapshot?
    /// Last known token expiry.
    var tokenExpiry: TokenExpiryInfo?
    /// When the token-expiry reminder was last posted (at most once per day).
    var expiryReminderSentAt: Date?
    /// The diff baseline when it differs from `snapshot` (see `SnapshotDiffer.baseline`): partial
    /// MRs keep earlier data, carried MRs stay in. nil = `snapshot` is the baseline.
    var baseline: InstanceSnapshot?
    /// When each carried MR (by id) first went missing; dropped after `SnapshotDiffer.carryLimit`.
    var carriedSince: [String: Date]?

    init(snapshot: InstanceSnapshot? = nil, tokenExpiry: TokenExpiryInfo? = nil, expiryReminderSentAt: Date? = nil,
         baseline: InstanceSnapshot? = nil, carriedSince: [String: Date]? = nil) {
        self.snapshot = snapshot
        self.tokenExpiry = tokenExpiry
        self.expiryReminderSentAt = expiryReminderSentAt
        self.baseline = baseline
        self.carriedSince = carriedSince
    }

    /// What the next fetch is compared with.
    var diffBaseline: InstanceSnapshot? { baseline ?? snapshot }

    /// Forgets the data and baseline (keeps token expiry and reminder state).
    mutating func clearData() {
        snapshot = nil
        baseline = nil
        carriedSince = nil
    }
}

/// Persists `CachedInstanceRecord`s.
protocol SnapshotCaching: Sendable {
    /// Loads records of `instanceIDs`. Synchronous: called once at launch so the first frame
    /// already shows data. Unreadable, outdated or orphaned files are removed.
    func loadAll(instanceIDs: Set<UUID>) -> [UUID: CachedInstanceRecord]
    /// Writes (replaces) the record of `instanceID`.
    func save(_ record: CachedInstanceRecord, for instanceID: UUID) async
    /// Deletes the record of `instanceID`.
    func remove(instanceID: UUID) async
}

/// One JSON file per instance under `<Application Support>/<bundle id>/Snapshots/<uuid>.json`.
///
/// Files are versioned (`formatVersion`); unknown versions and corrupt files are deleted, never
/// fatal. Writes are atomic (temp file + rename) and serialized by the actor, off the main actor.
actor FileSnapshotCache: SnapshotCaching {
    /// Bump when the stored shape changes incompatibly; old files are then discarded.
    static let formatVersion = 1

    private struct Envelope: Codable {
        var formatVersion: Int
        var instanceID: UUID
        var savedAt: Date
        var record: CachedInstanceRecord
    }

    private struct VersionProbe: Decodable {
        var formatVersion: Int?
    }

    nonisolated let directory: URL

    /// `directory` = the folder holding the snapshot files.
    init(directory: URL) {
        self.directory = directory
    }

    /// The app's default location, or nil when Application Support can't be determined.
    static func defaultDirectory() -> URL? {
        AppIdentity.applicationSupportDirectory?.appending(path: "Snapshots", directoryHint: .isDirectory)
    }

    nonisolated func loadAll(instanceIDs: Set<UUID>) -> [UUID: CachedInstanceRecord] {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [:] }
        var result: [UUID: CachedInstanceRecord] = [:]
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", let id = UUID(uuidString: name) else {
                // Leftover temp files or foreign files in our own folder.
                if !file.lastPathComponent.hasPrefix(".") { try? fileManager.removeItem(at: file) }
                continue
            }
            guard instanceIDs.contains(id) else {
                try? fileManager.removeItem(at: file)
                continue
            }
            guard let record = Self.read(file, expecting: id) else {
                Log.cache.notice("Discarded an unreadable snapshot cache file")
                try? fileManager.removeItem(at: file)
                continue
            }
            result[id] = record
        }
        return result
    }

    func save(_ record: CachedInstanceRecord, for instanceID: UUID) async {
        let envelope = Envelope(formatVersion: Self.formatVersion, instanceID: instanceID, savedAt: Date(), record: record)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.encoder.encode(envelope)
            try data.write(to: fileURL(instanceID), options: [.atomic])
        } catch {
            Log.cache.error("Writing the snapshot cache failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func remove(instanceID: UUID) async {
        try? FileManager.default.removeItem(at: fileURL(instanceID))
    }

    private nonisolated func fileURL(_ instanceID: UUID) -> URL {
        directory.appending(path: instanceID.uuidString + ".json", directoryHint: .notDirectory)
    }

    private static func read(_ file: URL, expecting id: UUID) -> CachedInstanceRecord? {
        guard let data = try? Data(contentsOf: file),
              let probe = try? decoder.decode(VersionProbe.self, from: data),
              probe.formatVersion == formatVersion,
              let envelope = try? decoder.decode(Envelope.self, from: data),
              envelope.instanceID == id
        else { return nil }
        var record = envelope.record
        if let snapshot = record.snapshot, snapshot.instanceID != id || snapshot.mergeRequests.contains(where: { $0.instanceID != id }) {
            record.snapshot = nil
        }
        if let baseline = record.baseline, baseline.instanceID != id || baseline.mergeRequests.contains(where: { $0.instanceID != id }) {
            record.baseline = nil
            record.carriedSince = nil
        }
        return record
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
