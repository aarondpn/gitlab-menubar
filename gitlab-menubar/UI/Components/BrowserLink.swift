import AppKit
import GitLabCore

/// Opens web pages in the default browser. Every caller passes a URL that already went through
/// `LinkPolicy` (item URLs, instance pages); the scheme is checked once more here so nothing but
/// http(s) can ever reach `NSWorkspace`.
enum BrowserLink {
    @discardableResult
    static func open(_ url: URL?) -> Bool {
        guard let url, LinkPolicy.isWebURL(url) else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// System Settings › Notifications (a fixed system URL, not server data).
    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
