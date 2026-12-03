import Foundation

/// What one request for notification permission produced, as reported by the system.
public struct NotificationPermissionResult: Hashable, Sendable {
    /// The system's `granted` answer.
    public var granted: Bool
    /// The permission read right after the request.
    public var status: NotificationAuthorization
    /// The system's error message, if the request failed (e.g. "Notifications are not allowed for
    /// this application").
    public var errorMessage: String?

    public init(granted: Bool, status: NotificationAuthorization, errorMessage: String? = nil) {
        self.granted = granted
        self.status = status
        self.errorMessage = errorMessage
    }

    /// How to read the result.
    public var outcome: NotificationPermissionOutcome {
        if status != .notDetermined { return .decided }
        if !granted, errorMessage != nil { return .refusedWithoutAsking }
        return .undecided
    }
}

/// The meaning of a `NotificationPermissionResult`.
public enum NotificationPermissionOutcome: Hashable, Sendable {
    /// The permission is settled (the user answered, now or earlier): authorized, provisional or denied.
    case decided
    /// macOS refused without asking: not granted, an error, and the status is still not determined.
    /// Typical when the app is not in an Applications folder or several copies are registered.
    case refusedWithoutAsking
    /// No error, but no decision either (e.g. the request was dismissed).
    case undecided
}

/// Where the running app bundle lives. Pure, so it can be tested and faked in previews.
public struct AppInstallLocation: Hashable, Sendable {
    public var bundleURL: URL
    public var homeDirectory: URL

    public init(bundleURL: URL, homeDirectory: URL) {
        self.bundleURL = bundleURL
        self.homeDirectory = homeDirectory
    }

    /// True when the bundle is inside `/Applications` or `~/Applications` (subfolders included).
    public var isInApplicationsFolder: Bool {
        let path = Self.path(of: bundleURL)
        let roots = ["/Applications", "\(Self.path(of: homeDirectory))/Applications"]
        return roots.contains { path.hasPrefix("\($0)/") }
    }

    /// The folder that contains the bundle, with the home folder shortened to "~"
    /// ("/Applications", "~/Downloads").
    public var folderDisplayPath: String {
        let folder = Self.path(of: bundleURL.deletingLastPathComponent())
        let home = Self.path(of: homeDirectory)
        if folder == home { return "~" }
        if folder.hasPrefix("\(home)/") { return "~\(folder.dropFirst(home.count))" }
        return folder
    }

    /// Standardized file path without a trailing slash.
    private static func path(of url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}

/// Why macOS refused a permission request without asking, with what the UI needs to explain it.
public struct NotificationPermissionRefusal: Hashable, Sendable {
    public var errorMessage: String?
    public var appLocation: AppInstallLocation

    public init(errorMessage: String?, appLocation: AppInstallLocation) {
        self.errorMessage = errorMessage
        self.appLocation = appLocation
    }
}

/// Progress and outcome of the last permission request started from the app.
public enum NotificationPermissionRequestState: Hashable, Sendable {
    /// Nothing to report.
    case idle
    /// Waiting for macOS (it may be showing its request).
    case requesting
    /// macOS refused without asking the user.
    case refusedWithoutAsking(NotificationPermissionRefusal)
    /// The request ended without a decision.
    case undecided
}

/// Inline notice for Settings › Notifications after a request that did not settle the permission.
public struct NotificationPermissionNotice: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case refusedWithoutAsking, undecided
    }

    public var kind: Kind
    public var title: String
    /// What happened and the likely reason.
    public var message: String
    /// What to do about it.
    public var recovery: String?
    /// Where this copy of the app runs from ("Running from ~/Downloads"), for a refusal.
    public var location: String?
    /// The app's location is the likely cause (it is outside the Applications folders).
    public var isLocationLikelyCause: Bool
    /// The system's own error message, for a tooltip.
    public var systemMessage: String?

    public init(kind: Kind, title: String, message: String, recovery: String? = nil, location: String? = nil,
                isLocationLikelyCause: Bool = false, systemMessage: String? = nil) {
        self.kind = kind
        self.title = title
        self.message = message
        self.recovery = recovery
        self.location = location
        self.isLocationLikelyCause = isLocationLikelyCause
        self.systemMessage = systemMessage
    }

    /// macOS refused without asking. Names the location as the likely cause only when the app
    /// really runs outside the Applications folders; otherwise points at duplicate copies.
    public static func refused(_ refusal: NotificationPermissionRefusal) -> NotificationPermissionNotice {
        let location = refusal.appLocation
        let outside = !location.isInApplicationsFolder
        let message = outside
            ? "macOS refused without asking you. The likely reason: this copy of GitLab Menubar isn't in the Applications folder. Having more than one copy of the app can cause this too."
            : "macOS refused without asking you. This copy is in the Applications folder, so the likely reason is another copy of GitLab Menubar on this Mac, such as an older download or a build."
        let recovery = outside
            ? "Move the app to Applications, delete any other copies, relaunch it and try again."
            : "Keep a single copy in Applications, delete the others, relaunch it and try again."
        return NotificationPermissionNotice(
            kind: .refusedWithoutAsking, title: "macOS didn't allow the request", message: message, recovery: recovery,
            location: "Running from \(location.folderDisplayPath)", isLocationLikelyCause: outside,
            systemMessage: refusal.errorMessage
        )
    }

    /// The request ended without a decision.
    public static let undecided = NotificationPermissionNotice(
        kind: .undecided, title: "No choice recorded yet",
        message: "macOS asks with a notification in the top-right corner of the screen. If you missed it, ask again and choose Allow there."
    )
}
