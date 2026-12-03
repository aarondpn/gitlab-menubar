import Foundation
import GitLabCore
@preconcurrency import UserNotifications

/// `NotificationService` on `UNUserNotificationCenter`.
///
/// The center is created lazily, on first use, and only when running from an app bundle:
/// `UNUserNotificationCenter.current()` raises an exception in processes without one (unit
/// tests, command-line hosts). Outside a bundle every call is a logged no-op.
@MainActor
final class UserNotificationService: NotificationService {
    private var center: UNUserNotificationCenter?
    private var delegate: NotificationDelegate?
    private let isAvailable: Bool

    init(isAvailable: Bool = AppIdentity.isAppBundle) {
        self.isAvailable = isAvailable
    }

    private func notificationCenter() -> UNUserNotificationCenter? {
        if let center { return center }
        guard isAvailable else {
            Log.notifications.notice("Notifications unavailable: not running from an app bundle")
            return nil
        }
        let created = UNUserNotificationCenter.current()
        created.delegate = delegate
        center = created
        return created
    }

    func activate(onOpen: @escaping @MainActor @Sendable (URL, UUID?) -> Void) {
        let delegate = NotificationDelegate(onOpen: onOpen)
        self.delegate = delegate
        notificationCenter()?.delegate = delegate
    }

    func authorizationStatus() async -> NotificationAuthorization {
        guard let center = notificationCenter() else { return .denied }
        return await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: Self.map(settings.authorizationStatus))
            }
        }
    }

    func requestAuthorization() async -> NotificationPermissionResult {
        guard let center = notificationCenter() else { return NotificationPermissionResult(granted: false, status: .denied) }
        let (granted, errorMessage): (Bool, String?) = await withCheckedContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    let nsError = error as NSError
                    Log.notifications.error("Authorization request failed (\(nsError.domain, privacy: .public) \(nsError.code)): \(nsError.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: (granted, error?.localizedDescription))
            }
        }
        let result = NotificationPermissionResult(granted: granted, status: await authorizationStatus(), errorMessage: errorMessage)
        Log.notifications.info("Notification permission granted: \(granted), status: \(result.status.rawValue, privacy: .public), outcome: \(String(describing: result.outcome), privacy: .public)")
        return result
    }

    func post(_ content: NotificationContent) async {
        guard let center = notificationCenter() else { return }
        let request = Self.request(for: content)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            center.add(request) { error in
                if let error { Log.notifications.error("Posting a notification failed: \(error.localizedDescription, privacy: .public)") }
                continuation.resume()
            }
        }
    }

    nonisolated static func request(for content: NotificationContent) -> UNNotificationRequest {
        let body = UNMutableNotificationContent()
        body.title = content.title
        body.subtitle = content.subtitle
        body.body = content.body
        body.threadIdentifier = content.threadID
        body.sound = content.playSound ? .default : nil
        var userInfo: [String: String] = [:]
        if let url = content.url { userInfo[NotificationComposer.urlKey] = url.absoluteString }
        if let id = content.instanceID { userInfo[NotificationComposer.instanceKey] = id.uuidString }
        if !userInfo.isEmpty { body.userInfo = userInfo }
        return UNNotificationRequest(identifier: content.id, content: body, trigger: nil)
    }

    nonisolated static func map(_ status: UNAuthorizationStatus) -> NotificationAuthorization {
        switch status {
        case .authorized: .authorized
        case .provisional: .provisional
        case .denied: .denied
        case .notDetermined: .notDetermined
        @unknown default: .authorized
        }
    }
}

/// Shows banners while the app is active (it is an agent app, so it often is) and hands the URL
/// and instance in `userInfo` of a clicked notification to `onOpen` (the backend checks it with
/// `LinkPolicy` before anything is opened). Immutable, therefore Sendable; the system may call it
/// on any thread.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let onOpen: @MainActor @Sendable (URL, UUID?) -> Void

    init(onOpen: @escaping @MainActor @Sendable (URL, UUID?) -> Void) {
        self.onOpen = onOpen
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        let url = (userInfo[NotificationComposer.urlKey] as? String).flatMap(URL.init(string:))
        let instanceID = (userInfo[NotificationComposer.instanceKey] as? String).flatMap(UUID.init(uuidString:))
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let url {
            let onOpen = onOpen
            Task { @MainActor in onOpen(url, instanceID) }
        }
        completionHandler()
    }
}
