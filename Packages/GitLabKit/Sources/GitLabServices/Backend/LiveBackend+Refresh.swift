import Foundation
import GitLabCore

/// One refresh of one instance: fetch, map, diff, publish, cache, notify.
extension LiveBackend {
    /// Called by the scheduler (never concurrently for the same instance).
    func refreshInstance(_ id: UUID) async -> RefreshOutcome {
        guard let model, let instance = instance(id), instance.isEnabled else { return .skipped }
        let generation = generations[id, default: 0]
        model.beginRefresh(instanceID: id, at: now)
        do {
            // Instances are https-only; an address that isn't (older settings, edited defaults) is
            // reported instead of being blocked by App Transport Security.
            _ = try GitLabInstance.validatedBaseURL(from: instance.baseURL.absoluteString)
            let token = try await dependencies.tokenStore.token(for: id)
            let client = makeClient(for: instance, token: token)
            let fetched = try await client.fetchMergeRequests()
            guard isCurrent(id, generation) else { return discard(id, generation) }
            let fetchedAt = now
            guard let (snapshot, completeness) = MergeRequestMapper.mapped(from: fetched, instance: instance, fetchedAt: fetchedAt) else {
                throw GitLabError.decoding(detail: "The current user is missing from the response.")
            }
            if !completeness.isComplete {
                Log.refresh.notice("Incomplete fetch: \(completeness.incompleteLists.count) list(s) may miss merge requests, \(completeness.partialIDs.count) with partial data")
            }

            let settings = model.settings.notifications
            let previous = records[id]?.diffBaseline
            var events = SnapshotDiffer.events(old: previous, new: snapshot, instance: instance, settings: settings,
                                               now: fetchedAt, skipping: completeness.partialIDs)
            let plan = SnapshotDiffer.disappearancePlan(old: previous, new: snapshot, completeness: completeness,
                                                        looksUpMergedOrClosed: settings.shouldDeliver(.mergedOrClosed))
            var carried = plan.carry
            if !plan.lookup.isEmpty {
                // Best effort: without an answer nothing is posted (never guess "merged"), and the
                // MRs stay in the baseline until there is one.
                if let lookups = try? await client.lookupStates(ids: plan.lookup.map(\.id)) {
                    events += SnapshotDiffer.mergedOrClosedEvents(candidates: plan.lookup, lookups: lookups, me: snapshot.user,
                                                                  instance: instance, settings: settings, now: fetchedAt)
                    carried += plan.lookup.filter { mr in
                        switch lookups[mr.id]?.state {
                        case .opened?, .locked?, .unknown?: true
                        case .merged?, .closed?, nil: false
                        }
                    }
                } else {
                    carried += plan.lookup
                }
                guard isCurrent(id, generation) else { return discard(id, generation) }
            }

            model.apply(snapshot)
            var record = records[id] ?? CachedInstanceRecord()
            let carriedSince = Self.carriedSince(carried, previous: record.carriedSince, now: fetchedAt)
            carried = carried.filter { carriedSince[$0.id] != nil }
            let baseline = SnapshotDiffer.baseline(previous: previous, current: snapshot, partialIDs: completeness.partialIDs,
                                                   carried: carried)
            record.snapshot = snapshot
            record.baseline = baseline == snapshot ? nil : baseline
            record.carriedSince = carriedSince.isEmpty ? nil : carriedSince
            records[id] = record
            updateCachedUser(id, user: snapshot.user)

            events += await tokenExpiryEvents(for: instance, client: client, settings: settings, generation: generation)
            guard isCurrent(id, generation) else { return discard(id, generation) }
            await saveRecord(id)
            await deliver(events, for: instance)
            return .success
        } catch {
            let error = ErrorMapping.error(forTransportError: error)
            guard isCurrent(id, generation) else { return discard(id, generation) }
            model.fail(instanceID: id, error: error, at: now)
            if error != .cancelled { Log.refresh.notice("Refresh failed: \(error.title, privacy: .public)") }
            return .failure(error)
        }
    }

    /// The instance still exists, is enabled, and nothing changed its token/base URL since `generation`.
    func isCurrent(_ id: UUID, _ generation: Int) -> Bool {
        !Task.isCancelled && generations[id, default: 0] == generation && instance(id)?.isEnabled == true
    }

    /// Drops a stale result. Clears the refreshing flag if the instance is still listed, unless a
    /// newer refresh (started after a token or base URL change) is already running and owns it.
    private func discard(_ id: UUID, _ generation: Int) -> RefreshOutcome {
        let superseded = generations[id, default: 0] != generation && scheduler.refreshingInstanceIDs.contains(id)
        if instance(id) != nil, !superseded { model?.fail(instanceID: id, error: .cancelled, at: now) }
        return .skipped
    }

    /// First-missing dates of the carried MRs; entries older than `SnapshotDiffer.carryLimit` are dropped.
    nonisolated static func carriedSince(_ carried: [MergeRequest], previous: [String: Date]?, now: Date) -> [String: Date] {
        var result: [String: Date] = [:]
        for mr in carried {
            let since = previous?[mr.id] ?? now
            if now.timeIntervalSince(since) < SnapshotDiffer.carryLimit { result[mr.id] = since }
        }
        return result
    }

    func makeClient(for instance: GitLabInstance, token: String) -> GitLabClient {
        let support = fieldSupport[instance.id] ?? FieldSupport()
        fieldSupport[instance.id] = support
        return GitLabClient(baseURL: instance.baseURL, token: token, transport: dependencies.transport, fieldSupport: support)
    }

    /// Keeps the instance's cached token owner in sync (shown in Settings).
    private func updateCachedUser(_ id: UUID, user: GitLabUser) {
        guard let index = instances.firstIndex(where: { $0.id == id }), instances[index].user != user else { return }
        instances[index].user = user
        persistInstances()
    }

    /// Re-reads token metadata once a day and returns the reminder event when one is due. State is
    /// read again after the network call, and nothing is written when the token or base URL
    /// changed (or the instance went away) meanwhile.
    private func tokenExpiryEvents(for instance: GitLabInstance, client: GitLabClient, settings: NotificationSettings,
                                   generation: Int) async -> [MergeRequestEvent] {
        let id = instance.id
        let checkedAt = now
        let lastCheck = records[id]?.tokenExpiry?.checkedAt
        if lastCheck.map({ checkedAt.timeIntervalSince($0) >= TokenExpiryReminder.metadataRefreshInterval }) ?? true {
            let metadata = await client.tokenMetadata()
            guard isCurrent(id, generation) else { return [] }
            var record = records[id] ?? CachedInstanceRecord()
            // Unknown metadata keeps the last known expiry; the check date avoids asking again soon.
            let expiresAt = metadata.map(\.expiresAt) ?? record.tokenExpiry?.expiresAt
            record.tokenExpiry = TokenExpiryInfo(expiresAt: expiresAt, checkedAt: checkedAt)
            records[id] = record
            model?.setTokenExpiry(record.tokenExpiry, for: id)
        }
        guard var record = records[id] else { return [] }
        var events: [MergeRequestEvent] = []
        if settings.shouldDeliver(.tokenExpiringSoon),
           let expiresAt = record.tokenExpiry?.expiresAt,
           TokenExpiryReminder.isDue(expiry: record.tokenExpiry, lastSentAt: record.expiryReminderSentAt, now: checkedAt) {
            events.append(.tokenExpiringSoon(instance: instance, expiresAt: expiresAt, now: checkedAt))
            record.expiryReminderSentAt = checkedAt
            records[id] = record
        }
        return events
    }

    /// Posts events (MR events collapsed into one summary above the threshold).
    private func deliver(_ events: [MergeRequestEvent], for instance: GitLabInstance) async {
        guard !events.isEmpty, let settings = model?.settings.notifications, settings.isEnabled else { return }
        let contents = NotificationComposer.contents(for: events, instance: instance, playSound: settings.playSound, now: now)
        Log.notifications.info("Posting \(contents.count) notification(s) for \(events.count) event(s)")
        for content in contents {
            await dependencies.notifications.post(content)
        }
    }
}
