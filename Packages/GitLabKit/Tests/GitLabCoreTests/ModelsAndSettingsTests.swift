import Foundation
import Testing
@testable import GitLabCore

@Suite("Settings")
struct SettingsTests {
    @Test func roundTrip() throws {
        let suite = "com.aarondpn.gitlab-menubar.tests.roundtrip"
        let store = SettingsStore.ephemeral(suiteName: suite)
        defer { store.defaults?.removePersistentDomain(forName: suite) }
        #expect(store.loadSettings() == .default)

        var settings = AppSettings(refreshInterval: .thirtySeconds, badgeMode: .reviewRequestsOnly, launchAtLogin: true)
        settings.notifications.isEnabled = false
        settings.notifications.playSound = false
        settings.notifications[.pipelineFixed] = true
        settings.notifications[.assigned] = false
        store.saveSettings(settings)
        #expect(store.loadSettings() == settings)

        let instances = [Fixtures.primaryInstance, Fixtures.secondaryInstance]
        store.saveInstances(instances)
        #expect(store.loadInstances() == instances)

        store.saveCollapsedSections([.drafts, .waitingOnOthers])
        #expect(store.loadCollapsedSections() == [.drafts, .waitingOnOthers])
    }

    @Test func notificationDefaults() {
        let settings = NotificationSettings()
        for kind in MergeRequestEvent.Kind.allCases {
            #expect(settings[kind] == (kind != .pipelineFixed))
        }
        var copy = settings
        copy[.reviewRequested] = true
        #expect(copy.overrides.isEmpty)
        copy.isEnabled = false
        #expect(!copy.shouldDeliver(.reviewRequested))
    }

    @Test func tolerantDecoding() throws {
        let json = #"{"refreshInterval": 42, "badgeMode": "sparkles", "notifications": {"overrides": {"pipelineFixed": true, "removedKind": false}}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.refreshInterval == .oneMinute)
        #expect(settings.badgeMode == .attentionCount)
        #expect(settings.launchAtLogin == false)
        #expect(settings.notifications[.pipelineFixed])
        #expect(settings.notifications.isEnabled)
        let empty = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(empty == .default)
    }

    @Test func corruptDataFallsBackToDefaults() {
        let suite = "com.aarondpn.gitlab-menubar.tests.corrupt"
        let store = SettingsStore.ephemeral(suiteName: suite)
        defer { store.defaults?.removePersistentDomain(forName: suite) }
        store.defaults?.set(Data("not json".utf8), forKey: SettingsStore.Key.settings)
        #expect(store.loadSettings() == .default)
    }
}

@Suite("Models")
struct ModelTests {
    @Test func tolerantEnumsKeepUnknownValues() throws {
        let decoded = try JSONDecoder().decode([PipelineStatus].self, from: Data(#"["RUNNING","failed","SOMETHING_NEW"]"#.utf8))
        #expect(decoded == [.running, .failed, .unknown("SOMETHING_NEW")])
        #expect(decoded[2].family == .unknown)
        let encoded = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        #expect(encoded == #"["RUNNING","FAILED","SOMETHING_NEW"]"#)
        #expect(ReviewState(rawValue: "REVIEW_STARTED") == .reviewStarted)
        #expect(DetailedMergeStatus(rawValue: "NEED_REBASE") == .needRebase)
        #expect(DetailedMergeStatus(rawValue: "NEW_THING") == .unknown("NEW_THING"))
        #expect(MergeRequestState(rawValue: "merged") == .merged)
    }

    @Test func mergeRequestRoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = Fixtures.primarySnapshot(now: TestData.now)
        let data = try encoder.encode(snapshot)
        #expect(try decoder.decode(InstanceSnapshot.self, from: data) == snapshot)
    }

    @Test func baseURLNormalization() {
        let cases: [(String, String?)] = [
            ("gitlab.example.com", "https://gitlab.example.com"),
            ("  https://GitLab.Example.com/  ", "https://gitlab.example.com"),
            ("https://gitlab.example.com/gitlab/", "https://gitlab.example.com/gitlab"),
            ("https://gitlab.example.com/gitlab/api/graphql", "https://gitlab.example.com/gitlab"),
            ("https://gitlab.example.com/api/v4/", "https://gitlab.example.com"),
            ("https://gitlab.example.com/-/user_settings/personal_access_tokens?x=1", "https://gitlab.example.com"),
            ("gitlab.example.com:8443/gitlab", "https://gitlab.example.com:8443/gitlab"),
            ("https://user:secret@gitlab.example.com", "https://gitlab.example.com"),
            ("http://localhost:8080", nil),
            ("ftp://gitlab.example.com", nil),
            ("", nil),
            ("not a url", nil),
        ]
        for (input, expected) in cases {
            #expect(GitLabInstance.normalizedBaseURL(from: input)?.absoluteString == expected, "\(input)")
        }
    }

    @Test func inMemoryStoreRoundTripsWithoutDefaults() {
        let store = SettingsStore.inMemory()
        #expect(store.defaults == nil)
        #expect(store.loadSettings() == .default)
        store.saveSettings(AppSettings(refreshInterval: .twoMinutes))
        store.saveInstances([Fixtures.primaryInstance])
        #expect(store.loadSettings().refreshInterval == .twoMinutes)
        #expect(store.loadInstances() == [Fixtures.primaryInstance])
        #expect(SettingsStore.inMemory().loadInstances().isEmpty, "stores are independent")
    }

    @Test func baseURLValidationErrors() {
        func error(_ input: String) -> GitLabError? {
            do { _ = try GitLabInstance.validatedBaseURL(from: input); return nil } catch { return error }
        }
        #expect(error("http://gitlab.example.com") == .insecureBaseURL)
        #expect(error("HTTP://gitlab.example.com/gitlab") == .insecureBaseURL)
        #expect(error("ftp://gitlab.example.com") == .invalidBaseURL)
        #expect(error("javascript:alert(1)") == .invalidBaseURL)
        #expect(error("file:///etc/hosts") == .invalidBaseURL)
        #expect(error("https://") == .invalidBaseURL)
        #expect(error("gitlab example") == .invalidBaseURL)
        #expect(error("") == .invalidBaseURL)
        #expect(error("https://gitlab.example.com") == nil)
        #expect(GitLabError.insecureBaseURL.explanation.contains("https://"))
        #expect(GitLabError.insecureBaseURL.recovery == .editInstance)
        #expect(GitLabError.insecureBaseURL.isConfigurationProblem)
    }

    @Test func urlResolutionAndOrigin() {
        let plain = Fixtures.primaryInstance
        let prefixed = Fixtures.secondaryInstance
        #expect(plain.resolve(URL(string: "/uploads/a.png"))?.absoluteString == "https://gitlab.example.com/uploads/a.png")
        #expect(prefixed.resolve(URL(string: "/uploads/a.png"))?.absoluteString == "https://git.example.org/gitlab/uploads/a.png")
        #expect(prefixed.resolve(URL(string: "/gitlab/uploads/a.png"))?.absoluteString == "https://git.example.org/gitlab/uploads/a.png")
        #expect(plain.resolve(URL(string: "https://avatars.example.net/a?s=80"))?.absoluteString == "https://avatars.example.net/a?s=80")
        #expect(plain.resolve(URL(string: "//avatars.example.net/a"))?.absoluteString == "https://avatars.example.net/a")
        #expect(plain.resolve(nil) == nil)
        #expect(plain.isOwnOrigin(URL(string: "https://gitlab.example.com/api/graphql")!))
        #expect(plain.isOwnOrigin(URL(string: "https://gitlab.example.com:443/x")!))
        #expect(!plain.isOwnOrigin(URL(string: "https://avatars.example.net/a")!))
        #expect(!plain.isOwnOrigin(URL(string: "http://gitlab.example.com/x")!))
        #expect(prefixed.graphQLURL.absoluteString == "https://git.example.org/gitlab/api/graphql")
        #expect(prefixed.createTokenURL.absoluteString == "https://git.example.org/gitlab/-/user_settings/personal_access_tokens?name=GitLab%20Menubar&scopes=read_api")
        #expect(prefixed.displayHost == "git.example.org/gitlab")
    }

    @Test func approvals() {
        let ee = ApprovalSummary(approvedBy: [TestData.other], required: 2, left: 1, isApproved: false)
        #expect(ee.compactText == "1/2")
        #expect(!ee.isSatisfied)
        #expect(ee.description == "1 of 2 approvals (Other Person)")
        let ce = ApprovalSummary(approvedBy: [TestData.other, TestData.third], required: nil, left: nil, isApproved: true)
        #expect(ce.compactText == "2")
        #expect(ce.isSatisfied)
        #expect(ce.description == "Approved by Other Person and Third Person")
        #expect(ApprovalSummary(approvedBy: [], required: nil, left: nil, isApproved: false).isEmpty)
    }

    @Test func tokenValidationAndExpiry() {
        let user = TestData.me
        #expect(TokenValidation(user: user, scopes: ["read_api"]).hasRequiredScope)
        #expect(TokenValidation(user: user, scopes: ["api", "read_user"]).hasRequiredScope)
        #expect(!TokenValidation(user: user, scopes: ["read_user"]).hasRequiredScope)
        #expect(TokenValidation(user: user, scopes: nil).hasRequiredScope)
        let now = TestData.now
        #expect(TokenExpiryInfo(expiresAt: nil).status(now: now) == .noExpiry)
        #expect(TokenExpiryInfo(expiresAt: now.addingTimeInterval(-1)).status(now: now) == .expired)
        #expect(TokenExpiryInfo(expiresAt: now.addingTimeInterval(3 * 86_400)).status(now: now) == .expiringSoon(daysRemaining: 3))
        #expect(TokenExpiryInfo(expiresAt: now.addingTimeInterval(30 * 86_400)).status(now: now) == .valid(daysRemaining: 30))
    }

    @Test func errorsHavePresentableTexts() {
        let all: [GitLabError] = [.unauthorized, .insufficientScope, .forbidden, .invalidBaseURL, .insecureBaseURL,
                                  .redirected(status: 302), .unreachable(detail: nil), .tls(detail: nil),
                                  .rateLimited(retryAfter: 30), .server(status: 502), .server(status: 404),
                                  .decoding(detail: "x"), .graphQL(messages: ["boom"]), .tokenUnavailable, .cancelled]
        for error in all {
            #expect(!error.title.isEmpty)
            #expect(!error.explanation.isEmpty)
            // Shown in the popover, in banners and inside Settings: no "enter it in Settings" wording.
            #expect(!error.explanation.contains("Settings"), "\(error)")
        }
        #expect(GitLabError.from(httpStatus: 401) == .unauthorized)
        #expect(GitLabError.from(httpStatus: 403) == .forbidden)
        #expect(GitLabError.from(httpStatus: 403, indicatesMissingScope: true) == .insufficientScope)
        #expect(GitLabError.from(httpStatus: 302) == .redirected(status: 302))
        #expect(GitLabError.from(URLError(.appTransportSecurityRequiresSecureConnection)) == .insecureBaseURL)
        #expect(GitLabError.forbidden.recovery == .retry)
        #expect(!GitLabError.forbidden.isAuthenticationProblem)
        #expect(GitLabError.redirected(status: 302).recovery == .editInstance)
        #expect(GitLabError.from(httpStatus: 429, retryAfter: 5) == .rateLimited(retryAfter: 5))
        #expect(GitLabError.from(URLError(.cannotConnectToHost)).isConnectivityProblem)
        #expect(GitLabError.from(URLError(.timedOut)).recovery == .retry)
        #expect(GitLabError.from(URLError(.serverCertificateUntrusted)) == .tls(detail: URLError(.serverCertificateUntrusted).localizedDescription))
        #expect(GitLabError.from(CancellationError()) == .cancelled)
        #expect(GitLabError.unauthorized.recovery == .updateToken)
    }

    @Test func eventsCarryTexts() {
        let mr = Fixtures.primaryMergeRequests(now: TestData.now)[3]
        let instance = Fixtures.primaryInstance
        let failed = MergeRequestEvent.pipelineFailed(mr, instance: instance)
        #expect(failed.kind == .pipelineFailed)
        #expect(failed.body.contains("2 failed jobs"))
        #expect(failed.subtitle == "api-gateway !479")
        #expect(failed.url == mr.webURL)
        let token = MergeRequestEvent.tokenExpiringSoon(instance: instance, expiresAt: TestData.now.addingTimeInterval(86_400), now: TestData.now)
        #expect(token.title == "Access token expires tomorrow")
        #expect(token.mergeRequest == nil)
        let summary = MergeRequestEvent.summary(of: [failed, .approved(mr, instance: instance), .readyToMerge(mr, instance: instance)])
        #expect(summary.title == "3 updates on 1 merge request")
        #expect(MergeRequestEvent.Kind.allCases.count == 11)
    }
}
