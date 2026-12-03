import Foundation

/// One MR row, ready to display: the MR plus everything derived for it.
public struct MergeRequestItem: Identifiable, Hashable, Sendable {
    public var mergeRequest: MergeRequest
    public var attention: Attention
    /// The instance the MR belongs to (for resolving URLs and showing the instance name).
    public var instance: GitLabInstance
    /// My reviewer entry, if I'm a requested reviewer.
    public var myReview: Reviewer?
    /// The instance's last refresh failed; this row shows last known data.
    public var isStale: Bool

    public init(mergeRequest: MergeRequest, attention: Attention, instance: GitLabInstance, myReview: Reviewer?, isStale: Bool) {
        self.mergeRequest = mergeRequest
        self.attention = attention
        self.instance = instance
        self.myReview = myReview
        self.isStale = isStale
    }

    /// Builds an item, classifying `mergeRequest` for `currentUser`.
    public init(mergeRequest: MergeRequest, instance: GitLabInstance, currentUser: GitLabUser?, isStale: Bool = false) {
        self.init(
            mergeRequest: mergeRequest,
            attention: AttentionClassifier.classify(mergeRequest, currentUser: currentUser),
            instance: instance,
            myReview: currentUser.flatMap { mergeRequest.reviewer(matching: $0) },
            isStale: isStale
        )
    }

    public var id: MergeRequestKey { mergeRequest.key }
    public var section: AttentionSection { attention.section }
    public var primaryReason: AttentionReason { attention.primaryReason }

    /// Author avatar to load WITHOUT the token (resolved, checked by `LinkPolicy.fetchURL`).
    public var authorAvatarURL: URL? { avatarURL(for: mergeRequest.author) }

    /// Avatar of any user on this MR's instance (resolved, checked by `LinkPolicy.fetchURL`).
    public func avatarURL(for user: GitLabUser) -> URL? { LinkPolicy.fetchURL(user.avatarURL, for: instance) }

    /// The pipeline page to open, if there is a pipeline with a path on the instance's origin.
    public var pipelineURL: URL? { LinkPolicy.browserURL(mergeRequest.pipeline?.webURL, for: instance) }

    /// The MR page to open or copy; nil when the server delivered a link that fails `LinkPolicy`.
    public var webURL: URL? { LinkPolicy.browserURL(mergeRequest.webURL, for: instance) }

    /// Approval display data.
    public var approvals: ApprovalSummary { mergeRequest.approvals }
}

/// One popover section with its (already filtered and sorted) rows.
public struct MergeRequestSection: Identifiable, Hashable, Sendable {
    public var section: AttentionSection
    public var items: [MergeRequestItem]
    public var isCollapsed: Bool

    public init(section: AttentionSection, items: [MergeRequestItem], isCollapsed: Bool) {
        self.section = section
        self.items = items
        self.isCollapsed = isCollapsed
    }

    public var id: AttentionSection { section }
    public var title: String { section.title }
    public var count: Int { items.count }
}

/// What the popover body should show.
public enum PopoverContent: Hashable, Sendable {
    /// No instance configured: first-run onboarding.
    case onboarding
    /// Instances exist but all are disabled.
    case noEnabledInstances
    /// First load, nothing to show yet: skeleton.
    case loading
    /// Every enabled instance failed and there is no data at all.
    case failed(GitLabError)
    /// Loaded, zero open MRs (in the selected instance scope).
    case allClear
    /// The search text matches nothing.
    case noResults(query: String)
    /// The role filter (without search) matches nothing, e.g. nothing "To review".
    case emptyFilter(RoleFilter)
    /// Show `AppModel.sections`.
    case list
}

/// A banner above the list (unreachable with stale data, token problems, token expiring).
public struct StatusNotice: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case unreachable, authentication, tokenExpiringSoon, tokenExpired, error
    }

    public enum Severity: Int, Hashable, Sendable, Comparable {
        case info, warning, error
        public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var id: String { "\(instanceID.uuidString)-\(kind.rawValue)" }
    public var instanceID: UUID
    public var instanceName: String
    public var kind: Kind
    public var severity: Severity
    public var title: String
    public var message: String
    public var action: RecoveryAction
    /// When the shown (stale) data was fetched, if data is shown. Format it relatively in the UI.
    public var dataAsOf: Date?

    public init(instanceID: UUID, instanceName: String, kind: Kind, severity: Severity, title: String, message: String, action: RecoveryAction, dataAsOf: Date?) {
        self.instanceID = instanceID
        self.instanceName = instanceName
        self.kind = kind
        self.severity = severity
        self.title = title
        self.message = message
        self.action = action
        self.dataAsOf = dataAsOf
    }
}

/// Everything about one instance for headers, filters and the Settings list.
public struct InstanceSummary: Identifiable, Hashable, Sendable {
    public var instance: GitLabInstance
    public var status: InstanceStatus
    /// Token owner (from the latest snapshot, else the cached user).
    public var user: GitLabUser?
    /// `fetchedAt` of the data currently shown.
    public var lastUpdatedAt: Date?
    /// Data is shown but outdated (last refresh failed, or older than `AppModel.staleAfter`).
    public var isStale: Bool
    public var health: InstanceHealth
    public var mergeRequestCount: Int
    public var attentionCount: Int
    public var gitLabVersion: String?
    public var tokenExpiry: TokenExpiryInfo?
    public var tokenExpiryStatus: TokenExpiryStatus

    public var id: UUID { instance.id }
    public var hasData: Bool { lastUpdatedAt != nil }
}

/// Visual state of the menu bar item.
public struct MenuBarBadge: Hashable, Sendable {
    public enum Style: String, Hashable, Sendable {
        /// Nothing needs attention (or count hidden).
        case normal
        /// `count` MRs need attention.
        case attention
        /// Every enabled instance is unreachable (VPN down).
        case offline
        /// Every enabled instance failed and at least one needs a new token.
        case needsToken
        /// No instance configured yet.
        case setup
    }

    public var style: Style
    /// Number to show next to the glyph; nil = glyph only.
    public var count: Int?
    /// VoiceOver label for the status item.
    public var accessibilityLabel: String
    /// Tooltip for the status item.
    public var help: String

    public init(style: Style, count: Int?, accessibilityLabel: String, help: String) {
        self.style = style
        self.count = count
        self.accessibilityLabel = accessibilityLabel
        self.help = help
    }

    /// Text for the count ("3", "99+"), nil when no count is shown.
    public var countText: String? {
        guard let count, count > 0 else { return nil }
        return count > 99 ? "99+" : "\(count)"
    }

    /// A small mark cut into the corner of the glyph.
    public enum Mark: String, Hashable, Sendable {
        /// "!" — a token needs attention.
        case exclamation
        /// "+" — connect a first instance.
        case plus
    }

    /// SF Symbol of the glyph, the same in every state (template-rendered).
    public static let glyphSymbolName = "arrow.triangle.merge"

    /// The mark drawn on the glyph, if any: `.needsToken` shows "!", `.setup` shows "+".
    public var mark: Mark? {
        switch style {
        case .needsToken: .exclamation
        case .setup: .plus
        case .normal, .attention, .offline: nil
        }
    }

    /// Glyph and count are drawn dimmed (every instance unreachable).
    public var isDimmed: Bool { style == .offline }
}

/// Settings window tabs.
public enum SettingsTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case instances, notifications, general, about
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .instances: "Instances"
        case .notifications: "Notifications"
        case .general: "General"
        case .about: "About"
        }
    }
    public var symbolName: String {
        switch self {
        case .instances: "server.rack"
        case .notifications: "bell.badge"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

/// A request to show Settings in a particular state (set by `AppModel.perform` / `requestSettings`).
/// The settings UI observes `AppModel.settingsRequest` and calls `consumeSettingsRequest()`.
public struct SettingsRequest: Identifiable, Hashable, Sendable {
    public enum Intent: String, Hashable, Sendable {
        /// Just show the tab.
        case show
        /// Open the "add instance" sheet.
        case addInstance
        /// Open the edit sheet of `instanceID`.
        case editInstance
        /// Open the edit sheet of `instanceID` focused on the token field.
        case updateToken
    }

    public var id: UUID
    public var tab: SettingsTab
    public var instanceID: UUID?
    public var intent: Intent

    public init(id: UUID = UUID(), tab: SettingsTab, instanceID: UUID? = nil, intent: Intent = .show) {
        self.id = id
        self.tab = tab
        self.instanceID = instanceID
        self.intent = intent
    }
}

/// What the UI has to do after `AppModel.perform(_:instanceID:)`.
public enum RecoveryOutcome: Hashable, Sendable {
    /// Done (e.g. refresh started).
    case handled
    /// Open the Settings window; `AppModel.settingsRequest` says where.
    case openSettingsWindow
    /// Open System Settings > Notifications (x-apple.systempreferences:com.apple.Notifications-Settings.extension).
    case openSystemNotificationSettings
}
