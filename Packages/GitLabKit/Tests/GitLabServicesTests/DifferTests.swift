import Foundation
import Testing
import GitLabCore
@testable import GitLabServices

@Suite("Snapshot differ")
struct DifferTests {
    typealias D = TestData
    let settings = NotificationSettings()
    let allOn: NotificationSettings = {
        var settings = NotificationSettings()
        settings[.pipelineFixed] = true
        return settings
    }()

    private func diff(_ old: [MergeRequest]?, _ new: [MergeRequest], settings: NotificationSettings? = nil) -> [MergeRequestEvent] {
        SnapshotDiffer.events(old: old.map { D.snapshot($0) }, new: D.snapshot(new), instance: D.instance,
                              settings: settings ?? allOn, now: D.now)
    }

    private func kinds(_ old: [MergeRequest]?, _ new: [MergeRequest], settings: NotificationSettings? = nil) -> [MergeRequestEvent.Kind] {
        diff(old, new, settings: settings).map(\.kind)
    }

    // MARK: Baseline and repetition

    @Test func firstFetchIsBaseline() {
        let review = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        #expect(diff(nil, [review, D.mr(2, pipeline: .failed)]).isEmpty)
    }

    @Test func differentTokenOwnerIsBaseline() {
        let review = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        let events = SnapshotDiffer.events(old: D.snapshot([], user: D.mia), new: D.snapshot([review]), instance: D.instance, settings: allOn, now: D.now)
        #expect(events.isEmpty)
        #expect(SnapshotDiffer.disappearedCandidates(old: D.snapshot([D.mr(5)], user: D.mia), new: D.snapshot([])).isEmpty)
    }

    @Test func unchangedStateNeverRenotifies() {
        let mrs = [
            D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)]),
            D.mr(2, pipeline: .failed, mergeStatus: .mergeable, conflicts: true, resolvable: 3),
            D.mr(3, roles: [.assignee], author: D.alex, assignees: [D.me], approvedBy: [D.alex]),
        ]
        #expect(diff(mrs, mrs).isEmpty)
    }

    // MARK: One test per event type

    @Test func reviewRequestedForNewMR() {
        let review = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        let events = diff([], [review])
        #expect(events.map(\.kind) == [.reviewRequested])
        #expect(events.first?.title == "Review requested")
        #expect(events.first?.url == review.webURL)
    }

    @Test func reviewRequestedAgain() {
        let reviewed = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .reviewed)])
        let again = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        let events = diff([reviewed], [again])
        #expect(events.map(\.kind) == [.reviewRequested])
        #expect(events.first?.title == "Review requested again")
    }

    @Test func startingMyReviewIsNotARequest() {
        let reviewed = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .reviewed)])
        let started = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .reviewStarted)])
        #expect(diff([reviewed], [started]).isEmpty)
        let fresh = D.mr(2, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .reviewStarted)])
        #expect(diff([], [fresh]).isEmpty)
    }

    @Test func assigned() {
        let mr = D.mr(1, roles: .assignee, author: D.alex, assignees: [D.me])
        #expect(kinds([], [mr]) == [.assigned])
        let before = D.mr(1, roles: .reviewer, author: D.alex, reviewers: [Reviewer(user: D.me, reviewState: .approved)])
        let after = D.mr(1, roles: [.reviewer, .assignee], author: D.alex, assignees: [D.me], reviewers: [Reviewer(user: D.me, reviewState: .approved)])
        #expect(kinds([before], [after]) == [.assigned])
    }

    @Test func pipelineFailed() {
        let events = diff([D.mr(1, pipeline: .running)], [D.mr(1, pipeline: .failed)])
        #expect(events.map(\.kind) == [.pipelineFailed])
        #expect(events.first?.title == "Pipeline failed")
    }

    @Test func newPipelineFailingAgainNotifiesAgain() {
        let old = D.mr(1, pipeline: .failed, pipelineID: "gid://gitlab/Ci::Pipeline/1")
        let new = D.mr(1, pipeline: .failed, pipelineID: "gid://gitlab/Ci::Pipeline/2")
        #expect(kinds([old], [new]) == [.pipelineFailed])
        #expect(kinds([old], [old]).isEmpty)
    }

    @Test func pipelineFixedOnlyWhenEnabled() {
        let old = D.mr(1, pipeline: .failed)
        let new = D.mr(1, pipeline: .success)
        #expect(kinds([old], [new]) == [.pipelineFixed])
        #expect(kinds([old], [new], settings: settings).isEmpty, "pipelineFixed is off by default")
    }

    @Test func approved() {
        let events = diff([D.mr(1)], [D.mr(1, approvedBy: [D.alex])])
        #expect(events.map(\.kind) == [.approved])
        #expect(events.first?.body.contains("Alex Kim") == true)
        // A second approver later: notify about the new one only.
        let second = diff([D.mr(1, approvedBy: [D.alex])], [D.mr(1, approvedBy: [D.alex, D.mia])])
        #expect(second.first?.body.hasPrefix("Mia Chen approved") == true)
    }

    @Test func changesRequested() {
        let old = D.mr(1, reviewers: [Reviewer(user: D.alex, reviewState: .unreviewed)])
        let new = D.mr(1, reviewers: [Reviewer(user: D.alex, reviewState: .requestedChanges)])
        let events = diff([old], [new])
        #expect(events.map(\.kind) == [.changesRequested])
        #expect(events.first?.body.hasPrefix("Alex Kim") == true)
    }

    @Test func changesRequestedFromMergeStatusWithoutReviewerStates() {
        let old = D.mr(1, reviewers: [Reviewer(user: D.alex)], mergeStatus: .notApproved)
        let new = D.mr(1, reviewers: [Reviewer(user: D.alex)], mergeStatus: .requestedChanges)
        #expect(kinds([old], [new]) == [.changesRequested])
    }

    @Test func newUnresolvedThreads() {
        let events = diff([D.mr(1, resolvable: 2, resolved: 1)], [D.mr(1, resolvable: 4, resolved: 1)])
        #expect(events.map(\.kind) == [.newUnresolvedThreads])
        #expect(events.first?.title == "2 new unresolved threads")
        #expect(kinds([D.mr(1, resolvable: 2)], [D.mr(1, resolvable: 2, resolved: 1)]).isEmpty, "resolving is not news")
    }

    @Test func readyToMerge() {
        #expect(kinds([D.mr(1, mergeStatus: .notApproved)], [D.mr(1, mergeStatus: .mergeable)]) == [.readyToMerge])
        #expect(kinds([D.mr(1, mergeStatus: .checking)], [D.mr(1, mergeStatus: .mergeable)]).isEmpty, "transient before: unknown, stay quiet")
        #expect(kinds([D.mr(1)], [D.mr(1, mergeStatus: .mergeable, autoMerge: true)]).isEmpty, "auto-merge handles it")
    }

    @Test func conflictsAndRebase() {
        #expect(diff([D.mr(1)], [D.mr(1, conflicts: true)]).map(\.title) == ["Merge conflicts"])
        #expect(diff([D.mr(1)], [D.mr(1, mergeStatus: .needRebase)]).map(\.title) == ["Needs rebase"])
        #expect(kinds([D.mr(1, conflicts: true)], [D.mr(1, conflicts: true, shouldBeRebased: true)]).isEmpty)
    }

    @Test func draftsSkipPipelineAndMergeabilityEvents() {
        let old = D.mr(1, draft: true)
        let new = D.mr(1, draft: true, pipeline: .failed, mergeStatus: .mergeable, conflicts: true)
        #expect(kinds([old], [new]).isEmpty)
    }

    @Test func mergedOrClosedAfterLookup() {
        let old = D.snapshot([D.mr(1), D.mr(2), D.mr(3, roles: .reviewer, author: D.alex), D.mr(4)])
        let new = D.snapshot([D.mr(4)])
        let candidates = SnapshotDiffer.disappearedCandidates(old: old, new: new)
        #expect(candidates.map(\.iid) == [1, 2], "only my MRs are looked up")
        let lookups: [String: MergeRequestStateLookup] = [
            candidates[0].id: MergeRequestStateLookup(id: candidates[0].id, state: .merged, mergeUser: D.alex),
            candidates[1].id: MergeRequestStateLookup(id: candidates[1].id, state: .closed),
        ]
        let events = SnapshotDiffer.mergedOrClosedEvents(candidates: candidates, lookups: lookups, me: D.me, instance: D.instance, settings: settings, now: D.now)
        #expect(events.map(\.title) == ["Merged", "Closed"])
        #expect(events.first?.mergeRequest?.state == .merged)
    }

    @Test func stillOpenOrUnknownDisappearedMRsStayQuiet() {
        let candidates = [D.mr(1), D.mr(2)]
        let lookups = [candidates[0].id: MergeRequestStateLookup(id: candidates[0].id, state: .opened)]
        let events = SnapshotDiffer.mergedOrClosedEvents(candidates: candidates, lookups: lookups, me: D.me, instance: D.instance, settings: settings, now: D.now)
        #expect(events.isEmpty)
    }

    // MARK: Own actions

    @Test func ownActionsDoNotNotify() {
        // I approved my own MR.
        #expect(kinds([D.mr(1)], [D.mr(1, approvedBy: [D.me])]).isEmpty)
        // I requested my own review / assigned myself on my MR.
        let mine = D.mr(2, roles: [.author, .assignee, .reviewer], assignees: [D.me], reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])
        #expect(kinds([D.mr(2, reviewers: [])], [mine]).filter { $0 == .reviewRequested || $0 == .assigned }.isEmpty)
        // Threads on an MR where nobody but me is involved.
        let solo = D.mr(3, reviewers: [], resolvable: 1)
        #expect(kinds([D.mr(3, reviewers: [])], [solo]).isEmpty)
        // I merged it myself.
        let candidate = D.mr(4)
        let lookups = [candidate.id: MergeRequestStateLookup(id: candidate.id, state: .merged, mergeUser: D.me)]
        #expect(SnapshotDiffer.mergedOrClosedEvents(candidates: [candidate], lookups: lookups, me: D.me, instance: D.instance, settings: settings, now: D.now).isEmpty)
        // My own "requested changes" as a reviewer of my own MR.
        let selfReview = D.mr(5, reviewers: [Reviewer(user: D.me, reviewState: .requestedChanges)])
        #expect(kinds([D.mr(5, reviewers: [Reviewer(user: D.me, reviewState: .unreviewed)])], [selfReview]).isEmpty)
    }

    // MARK: Settings

    @Test func settingsFilterEvents() {
        var off = NotificationSettings()
        off[.pipelineFailed] = false
        #expect(kinds([D.mr(1)], [D.mr(1, approvedBy: [D.alex], pipeline: .failed)], settings: off) == [.approved])
        let master = NotificationSettings(isEnabled: false)
        #expect(kinds([D.mr(1)], [D.mr(1, pipeline: .failed)], settings: master).isEmpty)
        #expect(SnapshotDiffer.mergedOrClosedEvents(candidates: [D.mr(1)], lookups: [D.mr(1).id: .init(id: D.mr(1).id, state: .closed)],
                                                    me: D.me, instance: D.instance, settings: master, now: D.now).isEmpty)
    }

    // MARK: Token expiry reminder

    @Test func tokenExpiryReminderOncePerDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = D.now
        let soon = TokenExpiryInfo(expiresAt: now.addingTimeInterval(3 * 86_400), checkedAt: now)
        #expect(TokenExpiryReminder.isDue(expiry: soon, lastSentAt: nil, now: now, calendar: calendar))
        #expect(!TokenExpiryReminder.isDue(expiry: soon, lastSentAt: now.addingTimeInterval(-60), now: now, calendar: calendar))
        #expect(TokenExpiryReminder.isDue(expiry: soon, lastSentAt: now.addingTimeInterval(-86_400), now: now, calendar: calendar))
        let far = TokenExpiryInfo(expiresAt: now.addingTimeInterval(30 * 86_400), checkedAt: now)
        #expect(!TokenExpiryReminder.isDue(expiry: far, lastSentAt: nil, now: now, calendar: calendar))
        let expired = TokenExpiryInfo(expiresAt: now.addingTimeInterval(-10), checkedAt: now)
        #expect(!TokenExpiryReminder.isDue(expiry: expired, lastSentAt: nil, now: now, calendar: calendar))
        #expect(!TokenExpiryReminder.isDue(expiry: nil, lastSentAt: nil, now: now, calendar: calendar))
    }
}

@Suite("Notification composition")
struct NotificationComposerTests {
    typealias D = TestData

    @Test func upToFourEventsArePostedIndividually() {
        let events = (1...4).map { MergeRequestEvent.pipelineFailed(D.mr($0), instance: D.instance, at: D.now) }
        let contents = NotificationComposer.contents(for: events, instance: D.instance, playSound: true, now: D.now)
        #expect(contents.count == 4)
        #expect(contents.allSatisfy { $0.threadID == "instance-" + D.instance.id.uuidString && $0.playSound })
        #expect(contents.first?.url == D.mr(1).webURL)
        #expect(contents.first?.id == events.first?.id)
    }

    @Test func moreThanFourCollapseIntoSummary() {
        let events = (1...5).map { MergeRequestEvent.approved(D.mr($0), instance: D.instance, by: [D.alex], at: D.now) }
        let contents = NotificationComposer.contents(for: events, instance: D.instance, playSound: false, now: D.now)
        #expect(contents.count == 1)
        let summary = MergeRequestEvent.summary(of: events)
        #expect(contents.first?.title == summary.title)
        #expect(contents.first?.body == summary.body)
        #expect(contents.first?.playSound == false)
        #expect(contents.first?.url?.absoluteString == "https://gitlab.example.com/dashboard/merge_requests")
    }

    @Test func summaryForOneMergeRequestOpensIt() {
        let mr = D.mr(1, pipeline: .failed)
        let events: [MergeRequestEvent] = [
            .pipelineFailed(mr, instance: D.instance, at: D.now), .conflicts(mr, instance: D.instance, at: D.now),
            .changesRequested(mr, instance: D.instance, at: D.now), .approved(mr, instance: D.instance, at: D.now),
            .newUnresolvedThreads(mr, instance: D.instance, newThreads: 2, at: D.now),
        ]
        let contents = NotificationComposer.contents(for: events, instance: D.instance, playSound: true, now: D.now)
        #expect(contents.count == 1)
        #expect(contents.first?.url == mr.webURL)
        #expect(contents.first?.instanceID == D.instance.id)
    }

    @Test func dashboardIsOnTheInstanceOrigin() {
        let prefixed = GitLabInstance(name: "P", baseURL: URL(string: "https://git.example.org/gitlab")!)
        let url = NotificationComposer.dashboardURL(for: prefixed)
        #expect(url.absoluteString == "https://git.example.org/gitlab/dashboard/merge_requests")
        #expect(LinkPolicy.browserURL(url, for: prefixed) == url)
    }

    @Test func noEventsNoNotifications() {
        #expect(NotificationComposer.contents(for: [], instance: D.instance, playSound: true, now: D.now).isEmpty)
    }

    @Test func liveRequestCarriesURLAndThread() {
        let content = NotificationContent(id: "x", title: "T", subtitle: "S", body: "B", threadID: "th",
                                          url: URL(string: "https://gitlab.example.com/a/-/merge_requests/1"),
                                          instanceID: D.instance.id, playSound: false)
        let request = UserNotificationService.request(for: content)
        #expect(request.identifier == "x")
        #expect(request.content.threadIdentifier == "th")
        #expect(request.content.userInfo[NotificationComposer.urlKey] as? String == "https://gitlab.example.com/a/-/merge_requests/1")
        #expect(request.content.userInfo[NotificationComposer.instanceKey] as? String == D.instance.id.uuidString)
        #expect(request.content.sound == nil)
    }
}
