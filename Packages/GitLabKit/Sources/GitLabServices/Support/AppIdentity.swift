import Foundation
import GitLabCore

/// Identity of the running app, with fallbacks for unit tests and command-line hosts
/// (no app bundle there, so `Bundle.main.bundleIdentifier` can be nil or a tool name).
enum AppIdentity {
    /// Bundle identifier used when the process has none (tests, command line hosts).
    static let fallbackBundleIdentifier = "com.aarondpn.gitlab-menubar"

    /// The bundle identifier: Keychain service, log subsystem and Application Support folder.
    static var bundleIdentifier: String {
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty, isAppBundle else { return fallbackBundleIdentifier }
        return id
    }

    /// Marketing version ("1.2.0"), or "dev" outside an app bundle.
    static var version: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard let value, !value.isEmpty else { return "dev" }
        return value
    }

    /// True when running from a real `.app` bundle. Some system services (notifications,
    /// SMAppService) only work there.
    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    /// Where the running bundle lives (symlinks resolved), for explaining refused notification requests.
    static var installLocation: AppInstallLocation {
        AppInstallLocation(bundleURL: Bundle.main.bundleURL.resolvingSymlinksInPath(),
                           homeDirectory: FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath())
    }

    /// `User-Agent` header, e.g. "GitLabMenubar/1.2.0 (macOS 15.3.1)".
    static var userAgent: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "GitLabMenubar/\(version) (macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion))"
    }

    /// `~/Library/Application Support/<bundle id>`. Nil only if the system can't name the folder.
    static var applicationSupportDirectory: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appending(path: bundleIdentifier, directoryHint: .isDirectory)
    }
}
