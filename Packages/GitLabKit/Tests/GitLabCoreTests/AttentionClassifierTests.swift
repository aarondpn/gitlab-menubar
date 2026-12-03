import Foundation
import Testing
@testable import GitLabCore

@Suite("Attention classifier")
struct AttentionClassifierTests {
    // MARK: Reviewer rules

    @Test("Reviewer states map to the right section and reason", arguments: [
        (ReviewState?.some(.unreviewed), false, AttentionSection.needsAttention, AttentionReason.reviewRequested),
        (.some(.unapproved), false, .needsAttention, .reviewRequested),
        (.some(.reviewStarted), false, .needsAttention, .reviewInProgress),
        (.some(.reviewed), false, .waitingOnOthers, .youReviewed),
        (.some(.approved), true, .waitingOnOthers, .youApproved),
        (.some(.requestedChanges), false, .waitingOnOthers, .youRequestedChanges),
        (nil, false, .needsAttention, .reviewRequested),
        (nil, true, .waitingOnOthers, .youApproved),
        (.some(.unknown("REVIEW_DELEGATED")), false, .needsAttention, .reviewRequested),
        (.some(.unknown("REVIEW_DELEGATED")), true, .waitingOnOthers, .youApproved),
    ])
    func reviewerStates(state: ReviewState?, approved: Bool, section: AttentionSection, reason: AttentionReason) {
        let attention = TestData.classify(TestData.reviewing(state, approved: approved))
        #expect(attention.section == section)
        #expect(attention.primaryReason == reason)
    }

    @Test func reviewerRoleWithoutReviewerEntryIsReviewRequested() {
        let mr = TestData.mr(roles: .reviewer, reviewers: [Reviewer(user: TestData.other, reviewState: .approved)])
        #expect(TestData.classify(mr).primaryReason == .reviewRequested)
    }

    @Test func reviewerOnDraftOfSomeoneElseStillNeedsAttention() {
        var mr = TestData.reviewing(.unreviewed)
        mr.draft = true
        #expect(TestData.classify(mr).section == .needsAttention)
    }

    // MARK: Mine rules

    @Test func pipelineFailed() {
        let a = TestData.classify(TestData.mr(pipeline: .failed))
        #expect(a.section == .needsAttention)
        #expect(a.primaryReason == .pipelineFailed)
    }

    @Test func conflictsFromFlagAndStatus() {
        #expect(TestData.classify(TestData.mr(conflicts: true)).primaryReason == .conflicts)
        #expect(TestData.classify(TestData.mr(mergeStatus: .conflict)).primaryReason == .conflicts)
    }

    @Test func needsRebaseFromFlagAndStatus() {
        #expect(TestData.classify(TestData.mr(shouldBeRebased: true)).primaryReason == .needsRebase)
        #expect(TestData.classify(TestData.mr(mergeStatus: .needRebase)).primaryReason == .needsRebase)
    }

    @Test func unresolvedThreads() {
        let a = TestData.classify(TestData.mr(resolvable: 5, resolved: 2))
        #expect(a.section == .needsAttention)
        #expect(a.primaryReason == .unresolvedThreads(3))
        #expect(a.primaryReason.title == "3 unresolved threads")
        #expect(AttentionReason.unresolvedThreads(1).title == "1 unresolved thread")
    }

    @Test func allThreadsResolvedIsNotAReason() {
        let a = TestData.classify(TestData.mr(resolvable: 2, resolved: 2))
        #expect(a.section == .waitingOnOthers)
    }

    @Test func changesRequestedByAReviewer() {
        let mr = TestData.mr(reviewers: [Reviewer(user: TestData.other, reviewState: .requestedChanges)])
        let a = TestData.classify(mr)
        #expect(a.section == .needsAttention)
        #expect(a.primaryReason == .changesRequested)
    }

    @Test func readyToMerge() {
        let mr = TestData.mr(reviewers: [Reviewer(user: TestData.other, reviewState: .approved, approved: true)], pipeline: .success, mergeStatus: .mergeable)
        let a = TestData.classify(mr)
        #expect(a.section == .needsAttention)
        #expect(a.reasons == [.readyToMerge])
    }

    @Test func noReviewer() {
        let a = TestData.classify(TestData.mr(reviewers: [], pipeline: .success))
        #expect(a.section == .needsAttention)
        #expect(a.reasons == [.noReviewer])
    }

    @Test func assigneeCountsAsMine() {
        let a = TestData.classify(TestData.mr(roles: .assignee, pipeline: .failed))
        #expect(a.primaryReason == .pipelineFailed)
    }

    // MARK: Waiting

    @Test func waitingForReviewAndPipelineRunning() {
        let a = TestData.classify(TestData.mr(pipeline: .running, mergeStatus: .ciStillRunning))
        #expect(a.section == .waitingOnOthers)
        #expect(a.reasons == [.waitingForReview, .pipelineRunning])
    }

    @Test func waitingForApproval() {
        let mr = TestData.mr(reviewers: [Reviewer(user: TestData.other, reviewState: .reviewed)], pipeline: .success, mergeStatus: .notApproved, approvalsLeft: 1)
        let a = TestData.classify(mr)
        #expect(a.section == .waitingOnOthers)
        #expect(a.primaryReason == .waitingForApproval)
    }

    @Test func blockedCheckingAndAutoMerge() {
        let reviewed = [Reviewer(user: TestData.other, reviewState: .approved, approved: true)]
        #expect(TestData.classify(TestData.mr(reviewers: reviewed, pipeline: .success, mergeStatus: .blockedStatus)).reasons == [.mergeBlocked])
        #expect(TestData.classify(TestData.mr(reviewers: reviewed, pipeline: .success, mergeStatus: .checking)).reasons == [.checkingMergeability])
        #expect(TestData.classify(TestData.mr(reviewers: reviewed, pipeline: nil, mergeStatus: .unknown("X"), autoMerge: true)).reasons == [.autoMergeEnabled])
    }

    @Test func fallbackWaitingReason() {
        let reviewed = [Reviewer(user: TestData.other, reviewState: .approved, approved: true)]
        let a = TestData.classify(TestData.mr(reviewers: reviewed, pipeline: .success, mergeStatus: .unknown("FUTURE")))
        #expect(a.section == .waitingOnOthers)
        #expect(a.reasons == [.waiting])
    }

    // MARK: Drafts

    @Test func draftGoesToDraftsAndKeepsProblems() {
        let a = TestData.classify(TestData.mr(draft: true, pipeline: .failed, resolvable: 1, resolved: 0))
        #expect(a.section == .drafts)
        #expect(a.reasons == [.pipelineFailed, .unresolvedThreads(1), .draft])
    }

    @Test func cleanDraftHasDraftReason() {
        let a = TestData.classify(TestData.mr(draft: true, reviewers: [], pipeline: .success, mergeStatus: .draftStatus))
        #expect(a.section == .drafts)
        #expect(a.reasons == [.draft])
    }

    @Test func draftNeverReadyToMergeOrNoReviewer() {
        let a = TestData.classify(TestData.mr(draft: true, reviewers: [], pipeline: .success, mergeStatus: .mergeable))
        #expect(!a.reasons.contains(.readyToMerge))
        #expect(!a.reasons.contains(.noReviewer))
    }

    // MARK: Precedence & merging

    @Test func reasonsAreOrderedByRank() {
        let mr = TestData.mr(reviewers: [Reviewer(user: TestData.other, reviewState: .requestedChanges)], pipeline: .failed,
                             conflicts: true, shouldBeRebased: true, resolvable: 2, resolved: 0)
        let a = TestData.classify(mr)
        #expect(a.reasons == [.pipelineFailed, .conflicts, .needsRebase, .unresolvedThreads(2), .changesRequested])
    }

    @Test func reviewRequestOutranksOwnProblems() {
        let mr = TestData.mr(roles: [.author, .reviewer], reviewers: [Reviewer(user: TestData.me, reviewState: .unreviewed)], pipeline: .failed)
        let a = TestData.classify(mr)
        #expect(a.section == .needsAttention)
        #expect(a.reasons.first == .reviewRequested)
        #expect(a.reasons.contains(.pipelineFailed))
    }

    @Test func authorAndReviewerWhoReviewedFallsBackToOwnState() {
        let mr = TestData.mr(roles: [.author, .reviewer],
                             reviewers: [Reviewer(user: TestData.me, reviewState: .reviewed), Reviewer(user: TestData.other, reviewState: .unreviewed)])
        let a = TestData.classify(mr)
        #expect(a.section == .waitingOnOthers)
        #expect(a.reasons.contains(.waitingForReview))
        #expect(a.reasons.contains(.youReviewed))
    }

    @Test func myOwnChangesRequestDoesNotCountAsChangesRequested() {
        let mr = TestData.mr(roles: [.author, .reviewer], reviewers: [Reviewer(user: TestData.me, reviewState: .requestedChanges), Reviewer(user: TestData.other, reviewState: .unreviewed)])
        #expect(!TestData.classify(mr).reasons.contains(.changesRequested))
    }

    @Test func draftAuthorWithReviewRequestNeedsAttention() {
        let mr = TestData.mr(roles: [.author, .reviewer], draft: true, reviewers: [Reviewer(user: TestData.me, reviewState: .unreviewed)])
        let a = TestData.classify(mr)
        #expect(a.section == .needsAttention)
        #expect(a.primaryReason == .reviewRequested)
        #expect(a.reasons.last == .draft)
    }

    @Test func duplicatesFromSeveralListsMergeIntoOneEntry() {
        let authored = TestData.mr(id: 7, roles: .author, updatedMinutesAgo: 20)
        let assigned = TestData.mr(id: 7, roles: .assignee, updatedMinutesAgo: 5)
        let other = TestData.mr(id: 8, roles: .reviewer)
        let merged = MergeRequest.mergingDuplicates([authored, other, assigned])
        #expect(merged.count == 2)
        #expect(merged[0].roles == [.author, .assignee])
        #expect(merged[0].updatedAt == assigned.updatedAt)
        #expect(merged[1].id == other.id)
    }

    @Test func sortingBySectionRankThenRecency() {
        let instance = TestData.instance
        func item(_ mr: MergeRequest) -> MergeRequestItem { MergeRequestItem(mergeRequest: mr, instance: instance, currentUser: TestData.me) }
        let olderReview = item(TestData.reviewing(.unreviewed).with(id: 1, minutesAgo: 100))
        let newerReview = item(TestData.reviewing(.unreviewed).with(id: 2, minutesAgo: 1))
        let failed = item(TestData.mr(id: 3, pipeline: .failed, updatedMinutesAgo: 0))
        let waiting = item(TestData.mr(id: 4, updatedMinutesAgo: 0))
        let draft = item(TestData.mr(id: 5, draft: true, updatedMinutesAgo: 0))
        let sorted = AttentionClassifier.sorted([draft, waiting, failed, olderReview, newerReview])
        #expect(sorted.map(\.mergeRequest.iid) == [2, 1, 3, 4, 5])
    }

    @Test func everyFixtureStateIsCovered() {
        let all = Fixtures.primaryMergeRequests(now: TestData.now).map { AttentionClassifier.classify($0, currentUser: Fixtures.me) }
            + Fixtures.secondaryMergeRequests(now: TestData.now).map { AttentionClassifier.classify($0, currentUser: Fixtures.meSecondary) }
        let reasons = Set(all.flatMap(\.reasons))
        let expected: [AttentionReason] = [.reviewRequested, .reviewInProgress, .pipelineFailed, .conflicts, .needsRebase,
                                           .unresolvedThreads(3), .changesRequested, .readyToMerge, .noReviewer,
                                           .waitingForReview, .waitingForApproval, .pipelineRunning, .autoMergeEnabled,
                                           .youApproved, .youRequestedChanges, .youReviewed, .draft]
        for reason in expected { #expect(reasons.contains(reason), "missing \(reason)") }
        #expect(Set(all.map(\.section)) == Set(AttentionSection.allCases))
        let families = Set((Fixtures.primaryMergeRequests() + Fixtures.secondaryMergeRequests()).compactMap { $0.pipeline?.status.family })
        #expect(families == Set(PipelineStatusFamily.allCases))
    }
}

extension MergeRequest {
    func with(id: Int, minutesAgo: Double) -> MergeRequest {
        var copy = self
        copy.id = "gid://gitlab/MergeRequest/\(id)"
        copy.iid = id
        copy.updatedAt = TestData.now.addingTimeInterval(-minutesAgo * 60)
        return copy
    }
}
