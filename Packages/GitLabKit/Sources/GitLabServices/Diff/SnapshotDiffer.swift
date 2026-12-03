import Foundation
import GitLabCore

/// Detects notification-worthy transitions between two complete snapshots of one instance.
///
/// Rules:
/// - No previous snapshot (first fetch for the instance) or a different token owner = baseline: no events.
/// - Only transitions notify; a state that was already true never does.
/// - MRs that are new in the lists only produce "review requested" and "assigned".
/// - Pipeline, ready-to-merge and conflict events are skipped for drafts (work in progress).
/// - My own detectable actions don't notify me: requesting my own review or assigning myself
///   on my MR, my own approval, my own review state, merging myself, and threads on an MR
///   where nobody but me is involved.
/// - The result is filtered by the notification settings (master switch + per-kind toggles).
///
/// Callers must only pass snapshots of fully successful refreshes; a failed or partial refresh
/// is never diffed (see `GitLabClient.fetchMergeRequests`).
enum SnapshotDiffer {
    /// Events for every MR of `new` compared with the baseline `old`. MRs in `skipping` (returned
    /// with errors inside their data, see `FetchCompleteness.partialIDs`) produce no events: a field
    /// that is null this time must not look like a change.
    static func events(old: InstanceSnapshot?, new: InstanceSnapshot, instance: GitLabInstance,
                       settings: NotificationSettings, now: Date, skipping: Set<String> = []) -> [MergeRequestEvent] {
        guard let old, isComparable(old: old, new: new) else { return [] }
        let me = new.user
        let before = Dictionary(old.mergeRequests.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var events: [MergeRequestEvent] = []
        for mr in new.mergeRequests where !skipping.contains(mr.id) {
            events += changes(before: before[mr.id], after: mr, me: me, instance: instance, now: now)
        }
        return events.filter { settings.shouldDeliver($0.kind) }
    }

    // MARK: Baseline

    /// How long an MR that vanished without a clear reason stays in the baseline (so that its
    /// return, e.g. after shifting between pages, doesn't notify again).
    static let carryLimit: TimeInterval = 24 * 60 * 60

    /// What to do with the MRs that were in the baseline but are missing from a fetch.
    struct DisappearancePlan: Hashable, Sendable {
        /// Mine, from complete lists: ask GitLab whether they were merged or closed.
        var lookup: [MergeRequest] = []
        /// Keep in the baseline for now (a list may be missing them, or they may come back).
        var carry: [MergeRequest] = []
    }

    /// Sorts vanished MRs: an MR from a list that may be incomplete is carried (never "merged");
    /// my MRs from complete lists are looked up when merged/closed notifications are on; other MRs
    /// from lists read over several pages are carried (they may have shifted between pages);
    /// everything else is gone.
    static func disappearancePlan(old: InstanceSnapshot?, new: InstanceSnapshot, completeness: FetchCompleteness,
                                  looksUpMergedOrClosed: Bool) -> DisappearancePlan {
        guard let old, isComparable(old: old, new: new) else { return DisappearancePlan() }
        let current = Set(new.mergeRequests.map(\.id))
        var plan = DisappearancePlan()
        for mr in old.mergeRequests where !current.contains(mr.id) {
            let lists = Set(MergeRequestList.allCases.filter { !mr.roles.isDisjoint(with: $0.role) })
            if !lists.isDisjoint(with: completeness.incompleteLists) {
                plan.carry.append(mr)
            } else if mr.roles.isMine && looksUpMergedOrClosed {
                plan.lookup.append(mr)
            } else if !lists.isDisjoint(with: completeness.pagedLists) {
                plan.carry.append(mr)
            }
        }
        return plan
    }

    /// The diff baseline to store after a successful fetch: `current`, except that
    /// - MRs with partial data keep their previous baseline entry,
    /// - a merge status GitLab is still computing keeps the previous settled status (so a later
    ///   settled change is still noticed, and a blip doesn't re-notify),
    /// - `carried` MRs (see `DisappearancePlan`) stay in.
    static func baseline(previous: InstanceSnapshot?, current: InstanceSnapshot, partialIDs: Set<String>,
                         carried: [MergeRequest]) -> InstanceSnapshot {
        // A first fetch is a baseline anyway (no events): keep everything.
        guard let previous, isComparable(old: previous, new: current) else { return current }
        let before = Dictionary(previous.mergeRequests.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = current
        result.mergeRequests = current.mergeRequests.compactMap { mr in
            // Partial data without an earlier entry: leave it out, so the next complete fetch
            // treats it as new (its events were skipped this time).
            guard let old = before[mr.id] else { return partialIDs.contains(mr.id) ? nil : mr }
            if partialIDs.contains(mr.id) { return old }
            var kept = mr
            if mr.mergeStatus.isTransient, !old.mergeStatus.isTransient { kept.mergeStatus = old.mergeStatus }
            return kept
        }
        let present = Set(result.mergeRequests.map(\.id))
        result.mergeRequests += carried.filter { !present.contains($0.id) }
        return result
    }

    /// My MRs (author or assignee) that were in the old snapshot and are missing from the new one.
    /// Their state must be looked up before anything is posted (merged, closed, or just no longer mine).
    static func disappearedCandidates(old: InstanceSnapshot?, new: InstanceSnapshot) -> [MergeRequest] {
        guard let old, isComparable(old: old, new: new) else { return [] }
        let current = Set(new.mergeRequests.map(\.id))
        return old.mergeRequests.filter { $0.roles.isMine && !current.contains($0.id) }
    }

    /// "Merged" / "Closed" events for looked-up candidates. MRs that are still open, unknown, or
    /// that I merged myself produce nothing.
    static func mergedOrClosedEvents(candidates: [MergeRequest], lookups: [String: MergeRequestStateLookup], me: GitLabUser,
                                     instance: GitLabInstance, settings: NotificationSettings, now: Date) -> [MergeRequestEvent] {
        guard settings.shouldDeliver(.mergedOrClosed) else { return [] }
        return candidates.compactMap { mr in
            guard mr.roles.isMine, let lookup = lookups[mr.id] else { return nil }
            var final = mr
            final.state = lookup.state
            switch lookup.state {
            case .merged:
                // Merged by me: my own doing, unless auto-merge was set (then GitLab reports the
                // user who set it, and the actual merge happened later without me).
                if let merger = lookup.mergeUser, merger.isSameUser(as: me), !mr.autoMergeEnabled { return nil }
                return .mergedOrClosed(final, instance: instance, merged: true, at: now)
            case .closed:
                return .mergedOrClosed(final, instance: instance, merged: false, at: now)
            case .opened, .locked, .unknown:
                return nil
            }
        }
    }

    // MARK: Per-MR rules

    static func changes(before: MergeRequest?, after mr: MergeRequest, me: GitLabUser, instance: GitLabInstance, now: Date) -> [MergeRequestEvent] {
        var events: [MergeRequestEvent] = []
        let authoredByMe = mr.author.isSameUser(as: me)

        // Review requested (new, or requested again after I had reviewed).
        if !authoredByMe, isReviewRequested(mr, me: me) {
            let wasPending = before.map { isReviewPending($0, me: me) } ?? false
            if !wasPending {
                events.append(.reviewRequested(mr, instance: instance, reRequested: before?.roles.isReviewer == true, at: now))
            }
        }

        // Assigned to me (not when I assigned myself to my own MR).
        if mr.roles.contains(.assignee), !authoredByMe, before?.roles.contains(.assignee) != true {
            events.append(.assigned(mr, instance: instance, at: now))
        }

        guard let before, mr.roles.isMine else { return events }

        if !mr.draft {
            let newFamily = mr.pipeline?.status.family
            let oldFamily = before.pipeline?.status.family
            if newFamily == .failed {
                // A different pipeline that failed again is a new failure.
                let newID = mr.pipeline?.id, oldID = before.pipeline?.id
                let differentPipeline = newID != nil && oldID != nil && newID != oldID
                if oldFamily != .failed || differentPipeline {
                    events.append(.pipelineFailed(mr, instance: instance, at: now))
                }
            } else if newFamily == .success, oldFamily == .failed {
                events.append(.pipelineFixed(mr, instance: instance, at: now))
            }

            if mr.mergeStatus == .mergeable, before.mergeStatus != .mergeable, !before.mergeStatus.isTransient, !mr.autoMergeEnabled {
                events.append(.readyToMerge(mr, instance: instance, at: now))
            }

            if mr.hasConflicts, !before.hasConflicts {
                events.append(.conflicts(mr, instance: instance, at: now))
            } else if mr.needsRebase, !mr.hasConflicts, !before.needsRebase, !before.hasConflicts {
                events.append(.conflicts(mr, instance: instance, rebaseOnly: true, at: now))
            }
        }

        let newApprovers = mr.approvedBy.filter { user in
            !user.isSameUser(as: me) && !before.approvedBy.contains { $0.isSameUser(as: user) }
        }
        if !newApprovers.isEmpty {
            events.append(.approved(mr, instance: instance, by: newApprovers, at: now))
        }

        let requesters = mr.reviewers.filter { reviewer in
            guard reviewer.reviewState == .requestedChanges, !reviewer.user.isSameUser(as: me) else { return false }
            return before.reviewers.first { $0.user.isSameUser(as: reviewer.user) }?.reviewState != .requestedChanges
        }
        if let first = requesters.first {
            events.append(.changesRequested(mr, instance: instance, by: first.user, at: now))
        } else if mr.mergeStatus == .requestedChanges, before.mergeStatus != .requestedChanges,
                  !mr.reviewers.contains(where: { $0.reviewState == .requestedChanges }) {
            // Servers without reviewer states: only the merge status tells.
            events.append(.changesRequested(mr, instance: instance, by: nil, at: now))
        }

        let added = mr.unresolvedThreads - before.unresolvedThreads
        if added > 0, !isOnlyMe(mr, me: me) {
            events.append(.newUnresolvedThreads(mr, instance: instance, newThreads: added, at: now))
        }
        return events
    }

    // MARK: Helpers

    /// Same token owner on both sides (otherwise the new snapshot is a fresh baseline).
    static func isComparable(old: InstanceSnapshot, new: InstanceSnapshot) -> Bool {
        old.instanceID == new.instanceID && old.user.isSameUser(as: new.user)
    }

    /// My review is (re)requested — the classifier's "Review requested" (shared rules in
    /// `AttentionClassifier.reviewerReason(for:currentUser:)`). Excludes "Review in progress",
    /// which is my own doing.
    static func isReviewRequested(_ mr: MergeRequest, me: GitLabUser) -> Bool {
        AttentionClassifier.reviewerReason(for: mr, currentUser: me) == .reviewRequested
    }

    /// My review is still owed (requested or in progress).
    static func isReviewPending(_ mr: MergeRequest, me: GitLabUser) -> Bool {
        AttentionClassifier.reviewerReason(for: mr, currentUser: me)?.isReviewRequest == true
    }

    /// Nobody but me is involved (author, assignees, reviewers): activity must be my own.
    static func isOnlyMe(_ mr: MergeRequest, me: GitLabUser) -> Bool {
        mr.author.isSameUser(as: me)
            && mr.assignees.allSatisfy { $0.isSameUser(as: me) }
            && mr.reviewers.allSatisfy { $0.user.isSameUser(as: me) }
    }
}
