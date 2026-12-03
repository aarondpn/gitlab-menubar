import Foundation
import Testing
@testable import GitLabCore

@Suite("Link policy")
struct LinkPolicyTests {
    let plain = Fixtures.primaryInstance
    let prefixed = Fixtures.secondaryInstance

    private func url(_ string: String) -> URL? { URL(string: string) }

    @Test func onlyWebURLsWithHostAndNoCredentials() {
        #expect(LinkPolicy.isWebURL(url("https://gitlab.example.com/a")!))
        #expect(LinkPolicy.isWebURL(url("http://gitlab.example.com/a")!))
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "x-gitlab-menubar://open", "data:text/html,hi",
                    "mailto:someone@example.com", "https://user:pass@gitlab.example.com/a", "https://user@gitlab.example.com/a",
                    "https:///no-host", "/relative/path"] {
            #expect(!LinkPolicy.isWebURL(url(bad)!), "\(bad)")
        }
    }

    @Test func browserURLRequiresTheInstanceOrigin() {
        #expect(LinkPolicy.browserURL(url("https://gitlab.example.com/g/p/-/merge_requests/1"), for: plain)?.absoluteString
                == "https://gitlab.example.com/g/p/-/merge_requests/1")
        // Relative paths are resolved (with the path prefix) and then accepted.
        #expect(LinkPolicy.browserURL(url("/oss/parser/-/pipelines/7"), for: prefixed)?.absoluteString
                == "https://git.example.org/gitlab/oss/parser/-/pipelines/7")
        let rejected = [
            "https://evil.example.net/g/p/-/merge_requests/1",   // other host
            "//evil.example.net/phish",                          // protocol-relative to another host
            "http://gitlab.example.com/g/p",                     // downgrade to http: other origin
            "https://gitlab.example.com:8443/g/p",               // other port
            "https://gitlab.example.com.evil.example.net/x",     // look-alike host
            "javascript:alert(document.cookie)",
            "file:///Users/someone/.ssh/id_ed25519",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "https://attacker@gitlab.example.com/x",
        ]
        for raw in rejected {
            #expect(LinkPolicy.browserURL(url(raw), for: plain) == nil, "\(raw)")
        }
        #expect(LinkPolicy.browserURL(nil, for: plain) == nil)
    }

    @Test func fetchURLAllowsOtherHostsButOnlyWeb() {
        #expect(LinkPolicy.fetchURL(url("https://avatars.example.net/a.png?s=80"), for: plain)?.host() == "avatars.example.net")
        #expect(LinkPolicy.fetchURL(url("/uploads/a.png"), for: prefixed)?.absoluteString == "https://git.example.org/gitlab/uploads/a.png")
        #expect(LinkPolicy.fetchURL(url("file:///etc/passwd"), for: plain) == nil)
        #expect(LinkPolicy.fetchURL(url("javascript:alert(1)"), for: plain) == nil)
        #expect(LinkPolicy.fetchURL(url("https://user:pw@avatars.example.net/a.png"), for: plain) == nil)
    }

    @Test func createTokenURLIsOnTheInstance() {
        #expect(LinkPolicy.createTokenURL(for: prefixed.baseURL)?.absoluteString
                == "https://git.example.org/gitlab/-/user_settings/personal_access_tokens?name=GitLab%20Menubar&scopes=read_api")
    }

    @Test @MainActor func itemsExposeOnlyGatedURLs() {
        var mr = Fixtures.primaryMergeRequests(now: TestData.now)[0]
        mr.webURL = URL(string: "javascript:alert(1)")!
        mr.pipeline?.webURL = URL(string: "https://evil.example.net/pipelines/1")
        mr.author.avatarURL = URL(string: "file:///etc/passwd")
        let item = MergeRequestItem(mergeRequest: mr, instance: plain, currentUser: Fixtures.me)
        #expect(item.webURL == nil)
        #expect(item.pipelineURL == nil)
        #expect(item.authorAvatarURL == nil)

        let good = MergeRequestItem(mergeRequest: Fixtures.primaryMergeRequests(now: TestData.now)[0], instance: plain, currentUser: Fixtures.me)
        #expect(good.webURL?.host() == "gitlab.example.com")
        #expect(good.pipelineURL?.host() == "gitlab.example.com")
    }
}

@Suite("Shared reviewer rules")
struct ReviewerReasonTests {
    @Test(arguments: [
        (ReviewState?.none, false, AttentionReason.reviewRequested),
        (.unreviewed, false, .reviewRequested),
        (.unreviewed, true, .youApproved),
        (.unapproved, false, .reviewRequested),
        (.reviewStarted, false, .reviewInProgress),
        (.reviewed, false, .youReviewed),
        (.approved, true, .youApproved),
        (.requestedChanges, false, .youRequestedChanges),
        (.unknown("REVIEW_DELEGATED"), false, .reviewRequested),
        (.unknown("REVIEW_DELEGATED"), true, .youApproved),
    ])
    func reviewerReason(state: ReviewState?, approved: Bool, expected: AttentionReason) {
        let mr = TestData.reviewing(state, approved: approved)
        #expect(AttentionClassifier.reviewerReason(for: mr, currentUser: TestData.me) == expected)
        // The classifier's section follows from the same reason.
        #expect((TestData.classify(mr).section == .needsAttention) == expected.isAttention)
    }

    @Test func notAReviewerHasNoReviewerReason() {
        #expect(AttentionClassifier.reviewerReason(for: TestData.mr(roles: .author), currentUser: TestData.me) == nil)
        // In the reviewer list without the reviewer role (server lists): not my review request.
        let listedOnly = TestData.mr(roles: .author, reviewers: [Reviewer(user: TestData.me, reviewState: .unreviewed)])
        #expect(AttentionClassifier.reviewerReason(for: listedOnly, currentUser: TestData.me) == nil)
        // Reviewer role but missing from the list: requested (surfacing beats hiding).
        let missing = TestData.mr(roles: .reviewer, reviewers: [])
        #expect(AttentionClassifier.reviewerReason(for: missing, currentUser: TestData.me) == .reviewRequested)
    }
}
