import Foundation

/// Poll interval choices.
public enum RefreshInterval: Int, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300

    public var id: Int { rawValue }
    public var seconds: TimeInterval { TimeInterval(rawValue) }
    public var duration: Duration { .seconds(rawValue) }

    /// "30 seconds", "1 minute", ...
    public var title: String {
        switch self {
        case .thirtySeconds: "30 seconds"
        case .oneMinute: "1 minute"
        case .twoMinutes: "2 minutes"
        case .fiveMinutes: "5 minutes"
        }
    }
}

/// What the menu bar item shows next to the glyph.
public enum BadgeMode: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    /// Number of MRs in "Needs attention".
    case attentionCount
    /// Only MRs where my review is requested.
    case reviewRequestsOnly
    /// Glyph only.
    case hidden

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .attentionCount: "Needs attention"
        case .reviewRequestsOnly: "Review requests only"
        case .hidden: "Hidden"
        }
    }

    public var description: String {
        switch self {
        case .attentionCount: "Count every merge request that needs you."
        case .reviewRequestsOnly: "Count only merge requests waiting for your review."
        case .hidden: "Show the icon without a number."
        }
    }
}

/// Notification preferences.
public struct NotificationSettings: Codable, Hashable, Sendable {
    /// Master switch.
    public var isEnabled: Bool
    /// Play the default sound.
    public var playSound: Bool
    /// Per-kind overrides of `Kind.isEnabledByDefault`, keyed by raw value. Unknown keys are kept;
    /// kinds without an entry use their default (so new kinds get sensible defaults).
    public private(set) var overrides: [String: Bool]

    public init(isEnabled: Bool = true, playSound: Bool = true, overrides: [String: Bool] = [:]) {
        self.isEnabled = isEnabled
        self.playSound = playSound
        self.overrides = overrides
    }

    /// Per-kind toggle. Bindable: `$model.settings.notifications[.pipelineFailed]`.
    public subscript(kind: MergeRequestEvent.Kind) -> Bool {
        get { overrides[kind.rawValue] ?? kind.isEnabledByDefault }
        set {
            if newValue == kind.isEnabledByDefault {
                overrides[kind.rawValue] = nil
            } else {
                overrides[kind.rawValue] = newValue
            }
        }
    }

    /// Master switch AND the kind's toggle.
    public func shouldDeliver(_ kind: MergeRequestEvent.Kind) -> Bool { isEnabled && self[kind] }

    private enum CodingKeys: String, CodingKey { case isEnabled, playSound, overrides }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? true
        playSound = (try? c.decodeIfPresent(Bool.self, forKey: .playSound)) ?? true
        overrides = (try? c.decodeIfPresent([String: Bool].self, forKey: .overrides)) ?? [:]
    }
}

/// All user preferences. Persisted as JSON by `SettingsStore`. Decoding is tolerant: missing or
/// invalid fields fall back to defaults instead of discarding the whole settings object.
public struct AppSettings: Codable, Hashable, Sendable {
    public var refreshInterval: RefreshInterval
    public var badgeMode: BadgeMode
    public var launchAtLogin: Bool
    public var notifications: NotificationSettings

    public init(refreshInterval: RefreshInterval = .oneMinute, badgeMode: BadgeMode = .attentionCount, launchAtLogin: Bool = false, notifications: NotificationSettings = NotificationSettings()) {
        self.refreshInterval = refreshInterval
        self.badgeMode = badgeMode
        self.launchAtLogin = launchAtLogin
        self.notifications = notifications
    }

    /// Defaults for a fresh install.
    public static let `default` = AppSettings()

    private enum CodingKeys: String, CodingKey { case refreshInterval, badgeMode, launchAtLogin, notifications }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        refreshInterval = (try? c.decodeIfPresent(RefreshInterval.self, forKey: .refreshInterval)) ?? .oneMinute
        badgeMode = (try? c.decodeIfPresent(BadgeMode.self, forKey: .badgeMode)) ?? .attentionCount
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? false
        notifications = (try? c.decodeIfPresent(NotificationSettings.self, forKey: .notifications)) ?? NotificationSettings()
    }
}
