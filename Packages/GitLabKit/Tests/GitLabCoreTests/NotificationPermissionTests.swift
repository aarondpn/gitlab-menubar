import Foundation
import Testing
@testable import GitLabCore

@Suite("Notification permission")
@MainActor
struct NotificationPermissionTests {
    static let home = URL(filePath: "/Users/tester", directoryHint: .isDirectory)
    static let refusal = NotificationPermissionResult(granted: false, status: .notDetermined,
                                                      errorMessage: "Notifications are not allowed for this application")

    static func location(_ path: String) -> AppInstallLocation {
        AppInstallLocation(bundleURL: URL(filePath: path, directoryHint: .isDirectory), homeDirectory: home)
    }

    static func model() -> (AppModel, SpyBackend) {
        let spy = SpyBackend()
        let model = AppModel(backend: spy, settingsStore: .inMemory())
        model.start()
        return (model, spy)
    }

    // MARK: Outcome mapping

    @Test func refusedWithoutAskingNeedsNoGrantAnErrorAndAnUndeterminedStatus() {
        #expect(Self.refusal.outcome == .refusedWithoutAsking)
    }

    @Test func settledStatusesAreDecided() {
        #expect(NotificationPermissionResult(granted: true, status: .authorized).outcome == .decided)
        #expect(NotificationPermissionResult(granted: false, status: .denied).outcome == .decided)
        #expect(NotificationPermissionResult(granted: true, status: .provisional).outcome == .decided)
        // An error with a settled status: the user was asked (now or earlier).
        #expect(NotificationPermissionResult(granted: false, status: .denied, errorMessage: "x").outcome == .decided)
    }

    @Test func undeterminedWithoutErrorIsUndecided() {
        #expect(NotificationPermissionResult(granted: false, status: .notDetermined).outcome == .undecided)
        #expect(NotificationPermissionResult(granted: true, status: .notDetermined).outcome == .undecided)
    }

    // MARK: App location

    @Test("Inside an Applications folder", arguments: [
        "/Applications/GitLabMenubar.app", "/Applications/Tools/GitLabMenubar.app",
        "/Users/tester/Applications/GitLabMenubar.app", "/Applications/../Applications/GitLabMenubar.app",
    ])
    func insideApplications(path: String) {
        #expect(Self.location(path).isInApplicationsFolder)
    }

    @Test("Outside the Applications folders", arguments: [
        "/Users/tester/Downloads/GitLabMenubar.app", "/tmp/build/Debug/GitLabMenubar.app", "/ApplicationsOld/GitLabMenubar.app",
        "/Users/other/Applications/GitLabMenubar.app", "/Volumes/GitLab Menubar/GitLabMenubar.app",
    ])
    func outsideApplications(path: String) {
        #expect(!Self.location(path).isInApplicationsFolder)
    }

    @Test func folderDisplayPathShortensHome() {
        #expect(Self.location("/Applications/GitLabMenubar.app").folderDisplayPath == "/Applications")
        #expect(Self.location("/Users/tester/Applications/GitLabMenubar.app").folderDisplayPath == "~/Applications")
        #expect(Self.location("/Users/tester/Downloads/GitLabMenubar.app").folderDisplayPath == "~/Downloads")
        #expect(Self.location("/Users/tester/GitLabMenubar.app").folderDisplayPath == "~")
        #expect(Self.location("/Users/testerX/GitLabMenubar.app").folderDisplayPath == "/Users/testerX")
        #expect(Self.location("/tmp/build/Debug/GitLabMenubar.app").folderDisplayPath == "/tmp/build/Debug")
    }

    // MARK: Notice texts

    @Test func refusalOutsideApplicationsBlamesTheLocation() {
        let refusal = NotificationPermissionRefusal(errorMessage: "boom", appLocation: Self.location("/Users/tester/Downloads/GitLabMenubar.app"))
        let notice = NotificationPermissionNotice.refused(refusal)
        #expect(notice.kind == .refusedWithoutAsking)
        #expect(notice.isLocationLikelyCause)
        #expect(notice.location == "Running from ~/Downloads")
        #expect(notice.message.contains("isn't in the Applications folder"))
        #expect(notice.recovery?.contains("Move the app to Applications") == true)
        #expect(notice.systemMessage == "boom")
    }

    @Test func refusalInsideApplicationsDoesNotBlameTheLocation() {
        let refusal = NotificationPermissionRefusal(errorMessage: nil, appLocation: Self.location("/Applications/GitLabMenubar.app"))
        let notice = NotificationPermissionNotice.refused(refusal)
        #expect(!notice.isLocationLikelyCause)
        #expect(notice.location == "Running from /Applications")
        #expect(!notice.message.contains("isn't in the Applications folder"))
        #expect(notice.message.contains("another copy"))
        #expect(notice.recovery?.contains("single copy in Applications") == true)
    }

    // MARK: Model state

    @Test func requestIsInFlightWhileTheBackendAsks() async {
        let (model, spy) = Self.model()
        #expect(model.notificationPermissionRequest == .idle)
        spy.permissionResult = NotificationPermissionResult(granted: true, status: .authorized)
        await model.requestNotificationPermission()
        #expect(spy.sawRequestInFlight == [true])
        #expect(model.notificationPermissionRequest == .idle)
        #expect(!model.isRequestingNotificationPermission)
        #expect(model.notificationAuthorization == .authorized)
        #expect(model.notificationPermissionNotice == nil)
    }

    @Test func refusalIsKeptWithTheAppLocation() async {
        let (model, spy) = Self.model()
        spy.permissionResult = Self.refusal
        spy.appLocation = Self.location("/Users/tester/Downloads/GitLabMenubar.app")
        await model.requestNotificationPermission()
        let expected = NotificationPermissionRefusal(errorMessage: Self.refusal.errorMessage, appLocation: spy.appLocation)
        #expect(model.notificationPermissionRequest == .refusedWithoutAsking(expected))
        #expect(model.notificationAuthorization == .notDetermined)
        #expect(model.notificationPermissionNotice == .refused(expected))
    }

    @Test func undecidedRequestShowsTheUndecidedNotice() async {
        let (model, spy) = Self.model()
        spy.permissionResult = NotificationPermissionResult(granted: false, status: .notDetermined)
        await model.requestNotificationPermission()
        #expect(model.notificationPermissionRequest == .undecided)
        #expect(model.notificationPermissionNotice == .undecided)
    }

    @Test func laterSettledStatusClearsTheRefusal() async {
        let (model, spy) = Self.model()
        spy.permissionResult = Self.refusal
        await model.requestNotificationPermission()
        // A refresh that still says "not determined" keeps the explanation.
        spy.currentAuthorization = .notDetermined
        await model.refreshNotificationAuthorization()
        #expect(model.notificationPermissionNotice != nil)
        // Allowed in System Settings: the explanation goes away.
        spy.currentAuthorization = .authorized
        await model.refreshNotificationAuthorization()
        #expect(model.notificationAuthorization == .authorized)
        #expect(model.notificationPermissionRequest == .idle)
        #expect(model.notificationPermissionNotice == nil)
    }

    @Test func successfulRetryClearsTheRefusal() async {
        let (model, spy) = Self.model()
        spy.permissionResult = Self.refusal
        await model.requestNotificationPermission()
        #expect(model.notificationPermissionNotice?.kind == .refusedWithoutAsking)
        spy.permissionResult = NotificationPermissionResult(granted: true, status: .authorized)
        await model.requestNotificationPermission()
        #expect(spy.sawRequestInFlight == [true, true])
        #expect(model.notificationPermissionNotice == nil)
        #expect(model.notificationAuthorization == .authorized)
    }

    @Test func deniedAnswerEndsTheRequestWithoutNotice() async {
        let (model, spy) = Self.model()
        spy.permissionResult = NotificationPermissionResult(granted: false, status: .denied)
        await model.requestNotificationPermission()
        #expect(model.notificationAuthorization == .denied)
        #expect(model.notificationPermissionNotice == nil)
    }

    @Test func silentBackendLeavesNoSpinner() async {
        let (model, spy) = Self.model()
        spy.permissionResult = nil
        await model.requestNotificationPermission()
        #expect(spy.sawRequestInFlight == [true])
        #expect(model.notificationPermissionRequest == .idle)
    }

    @Test func statusUpdateDuringARequestKeepsItInFlight() {
        let (model, _) = Self.model()
        model.beginNotificationPermissionRequest()
        model.setNotificationAuthorization(.authorized)
        #expect(model.isRequestingNotificationPermission)
    }

    // MARK: Preview scenarios

    @Test func previewScenarios() {
        let requesting = TestData.model(.notificationsRequesting)
        #expect(requesting.isRequestingNotificationPermission)
        #expect(requesting.notificationAuthorization == .notDetermined)

        let refused = TestData.model(.notificationsRefused)
        #expect(refused.notificationPermissionNotice?.kind == .refusedWithoutAsking)
        #expect(refused.notificationPermissionNotice?.isLocationLikelyCause == false)
        #expect(refused.notificationPermissionNotice?.location == "Running from /Applications")

        let outside = TestData.model(.notificationsRefusedOutsideApplications)
        #expect(outside.notificationPermissionNotice?.isLocationLikelyCause == true)
        #expect(outside.notificationPermissionNotice?.location == "Running from ~/Downloads")
    }

    @Test func previewRetryInRefusedScenarioIsRefusedAgain() async {
        let model = TestData.model(.notificationsRefusedOutsideApplications)
        await model.requestNotificationPermission()
        #expect(model.notificationPermissionNotice?.isLocationLikelyCause == true)
        let populated = TestData.model(.onboarding)
        await populated.requestNotificationPermission()
        #expect(populated.notificationAuthorization == .authorized)
    }
}
