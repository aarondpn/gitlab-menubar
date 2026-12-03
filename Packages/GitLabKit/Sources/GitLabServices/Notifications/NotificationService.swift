import Foundation
import GitLabCore

/// One notification ready to post.
struct NotificationContent: Hashable, Sendable {
    /// Identifier; posting again with the same id replaces the earlier notification.
    var id: String
    var title: String
    var subtitle: String
    var body: String
    /// Groups notifications per instance in Notification Center.
    var threadID: String
    /// Opened in the default browser when the notification is clicked, after `LinkPolicy`
    /// checked it against `instanceID`'s origin.
    var url: URL?
    /// The instance the notification belongs to (nil for the test notification).
    var instanceID: UUID?
    var playSound: Bool
}

/// Posts user notifications and reports the permission state.
@MainActor
protocol NotificationService: AnyObject {
    /// Prepares click handling (installs the delegate). Called once from `LiveBackend.start`,
    /// which the app calls before launching finishes, so a click that launched the app is handled.
    /// `onOpen` receives the clicked notification's URL and instance; it decides whether to open it.
    func activate(onOpen: @escaping @MainActor @Sendable (URL, UUID?) -> Void)
    /// Current permission.
    func authorizationStatus() async -> NotificationAuthorization
    /// Asks for permission (macOS shows its request once) and returns what happened: the system's
    /// answer, the permission afterwards and the system error, if any.
    func requestAuthorization() async -> NotificationPermissionResult
    /// Posts one notification. Failures are logged, never thrown.
    func post(_ content: NotificationContent) async
}

/// Turns events into notifications. Pure and unit-tested.
enum NotificationComposer {
    /// `userInfo` key carrying the URL to open.
    static let urlKey = "url"
    /// `userInfo` key carrying the instance UUID (the URL must be on its origin).
    static let instanceKey = "instance"

    /// One notification per event, or ONE summary when there are more than
    /// `MergeRequestEvent.summaryThreshold` events (core summary texts). A summary opens the MR
    /// when all events concern the same one, otherwise GitLab's merge request dashboard.
    ///
    /// The token-expiry reminder is always posted on its own (it opens the token page) and does
    /// not count towards the summary. Every URL is checked with `LinkPolicy` for `instance`.
    static func contents(for events: [MergeRequestEvent], instance: GitLabInstance, playSound: Bool, now: Date) -> [NotificationContent] {
        let reminders = events.filter { $0.kind == .tokenExpiringSoon }
        let events = events.filter { $0.kind != .tokenExpiringSoon }
        let thread = threadID(for: instance.id)
        let single = { (event: MergeRequestEvent) in
            NotificationContent(id: event.id, title: event.title, subtitle: event.subtitle, body: event.body, threadID: thread,
                                url: LinkPolicy.browserURL(event.url, for: instance), instanceID: instance.id, playSound: playSound)
        }
        if events.count > MergeRequestEvent.summaryThreshold {
            let summary = MergeRequestEvent.summary(of: events)
            return [NotificationContent(
                id: "summary|\(instance.id.uuidString)|\(Int(now.timeIntervalSince1970))",
                title: summary.title, subtitle: instance.name, body: summary.body, threadID: thread,
                url: LinkPolicy.browserURL(summaryURL(for: events, instance: instance), for: instance),
                instanceID: instance.id, playSound: playSound
            )] + reminders.map(single)
        }
        return (events + reminders).map(single)
    }

    /// The sample for "Send test notification".
    static func testContent(playSound: Bool) -> NotificationContent {
        NotificationContent(id: "test|\(UUID().uuidString)", title: "Notifications are working",
                            subtitle: "GitLab Menubar",
                            body: "You'll be notified about review requests, pipelines and approvals like this.",
                            threadID: "test", url: nil, instanceID: nil, playSound: playSound)
    }

    static func threadID(for instanceID: UUID) -> String { "instance-" + instanceID.uuidString }

    /// Target of a summary notification: the MR when every event concerns the same one, else the
    /// dashboard.
    static func summaryURL(for events: [MergeRequestEvent], instance: GitLabInstance) -> URL {
        let urls = Set(events.compactMap { $0.mergeRequest == nil ? nil : $0.url })
        if urls.count == 1, events.allSatisfy({ $0.mergeRequest != nil }), let only = urls.first { return only }
        return dashboardURL(for: instance)
    }

    /// GitLab's merge request dashboard on the instance's own origin (`<base>/dashboard/merge_requests`):
    /// on current GitLab the personal overview of the merge requests that need you (review requests,
    /// assigned, your own); it needs the signed-in browser session, never the token.
    static func dashboardURL(for instance: GitLabInstance) -> URL {
        instance.baseURL.appending(path: "dashboard/merge_requests")
    }
}
