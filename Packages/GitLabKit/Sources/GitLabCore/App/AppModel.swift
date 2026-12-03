import Foundation
import Observation

/// All UI-facing state and intents. Views read properties and call intents; they never talk to
/// the backend and never do data wrangling themselves.
///
/// Ownership: the model owns the backend; the backend holds the model weakly and pushes data in
/// through the "Backend entry points" section.
@MainActor
@Observable
public final class AppModel {
    // MARK: Dependencies

    /// The engine (LiveBackend or PreviewBackend).
    @ObservationIgnored public let backend: any AppBackend
    /// Persistence for settings and UI state.
    @ObservationIgnored public let settingsStore: SettingsStore
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var suppressSettingsCallback = false

    // MARK: State fed by the backend

    /// All configured instances (enabled and disabled), in display order.
    public private(set) var instances: [GitLabInstance] = []
    /// False until the backend published the instance list once (avoids an onboarding flash).
    public private(set) var hasLoadedInstances = false
    /// Latest data per instance (fresh or cached).
    public private(set) var snapshots: [UUID: InstanceSnapshot] = [:]
    /// Load status per instance. Missing entry = `InstanceStatus.initial`.
    public private(set) var statuses: [UUID: InstanceStatus] = [:]
    /// Known token expiry per instance.
    public private(set) var tokenExpiries: [UUID: TokenExpiryInfo] = [:]
    /// System notification permission.
    public private(set) var notificationAuthorization: NotificationAuthorization = .notDetermined
    /// Progress and outcome of the last permission request started from Settings.
    public private(set) var notificationPermissionRequest: NotificationPermissionRequestState = .idle
    /// All rows of all enabled instances, classified and sorted (no filter/search applied).
    public private(set) var allItems: [MergeRequestItem] = []

    // MARK: User-editable state

    /// User preferences. Bindable (`$model.settings.badgeMode`): every change is persisted and
    /// forwarded to `backend.settingsDidChange`.
    public var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            settingsStore.saveSettings(settings)
            if !suppressSettingsCallback { backend.settingsDidChange(settings) }
        }
    }

    /// Role filter (All / To review / Mine).
    public var roleFilter: RoleFilter = .all
    /// Search text; blank = no search.
    public var searchText: String = ""
    /// Selected instance (nil = all). Ignored when it doesn't name an enabled instance.
    public var instanceFilter: UUID?
    /// Collapsed sections (persisted).
    public var collapsedSections: Set<AttentionSection> {
        didSet {
            guard collapsedSections != oldValue else { return }
            settingsStore.saveCollapsedSections(collapsedSections)
        }
    }
    /// Pending request for the Settings window (see `SettingsRequest`).
    public private(set) var settingsRequest: SettingsRequest?

    // MARK: Init

    /// Creates the model. Call `start()` once the app is ready.
    public init(backend: any AppBackend, settingsStore: SettingsStore) {
        self.backend = backend
        self.settingsStore = settingsStore
        self.settings = settingsStore.loadSettings()
        self.collapsedSections = settingsStore.loadCollapsedSections()
    }

    /// A model on `PreviewBackend` with `scenario` applied synchronously (for SwiftUI previews and
    /// snapshot rendering). `interactive` simulates latency for validate/add/refresh (use for `--demo`).
    public static func preview(_ scenario: PreviewScenario = .populated, interactive: Bool = false, now: Date = .now) -> AppModel {
        let model = AppModel(
            backend: PreviewBackend(scenario: scenario, simulatesLatency: interactive, now: now),
            settingsStore: .inMemory()
        )
        model.start()
        return model
    }

    // MARK: Derived state

    /// Enabled instances, in display order.
    public var enabledInstances: [GitLabInstance] { instances.filter(\.isEnabled) }

    /// A notification permission request is waiting for macOS.
    public var isRequestingNotificationPermission: Bool { notificationPermissionRequest == .requesting }

    /// Explanation for Settings when the last permission request did not settle the permission
    /// (refused by macOS without asking, or no decision). Nil otherwise.
    public var notificationPermissionNotice: NotificationPermissionNotice? {
        switch notificationPermissionRequest {
        case .refusedWithoutAsking(let refusal): .refused(refusal)
        case .undecided: .undecided
        case .idle, .requesting: nil
        }
    }

    /// Show the onboarding flow (no instance configured).
    public var needsOnboarding: Bool { hasLoadedInstances && instances.isEmpty }

    /// Show the instance filter (more than one enabled instance).
    public var showsInstanceFilter: Bool { enabledInstances.count > 1 }

    /// The instance filter actually applied (nil when the selection is invalid or there is only one instance).
    public var effectiveInstanceFilter: UUID? {
        guard let instanceFilter, showsInstanceFilter, enabledInstances.contains(where: { $0.id == instanceFilter }) else { return nil }
        return instanceFilter
    }

    /// Any request in flight (header spinner).
    public var isRefreshing: Bool { statuses.values.contains { $0.isRefreshing } }

    /// The search text is not blank.
    public var isSearching: Bool { !MergeRequestSearch.terms(searchText).isEmpty }

    /// Status of an instance (`.initial` if unknown).
    public func status(for instanceID: UUID) -> InstanceStatus { statuses[instanceID] ?? .initial }

    /// Data is older than this (or the last refresh failed) -> stale. 3 × interval, at least 5 min.
    public var staleAfter: TimeInterval { max(3 * settings.refreshInterval.seconds, 300) }

    /// Rows in the instance scope (no role filter, no search).
    private var instanceScopedItems: [MergeRequestItem] {
        guard let filter = effectiveInstanceFilter else { return allItems }
        return allItems.filter { $0.instance.id == filter }
    }

    /// Rows after instance filter and search (no role filter). Basis of the role counts.
    private var searchedItems: [MergeRequestItem] {
        let scoped = instanceScopedItems
        guard isSearching else { return scoped }
        return scoped.filter { MergeRequestSearch.matches($0.mergeRequest, query: searchText) }
    }

    /// Rows after instance filter, search and role filter, sorted.
    public var filteredItems: [MergeRequestItem] {
        searchedItems.filter { roleFilter.includes($0.mergeRequest.roles) }
    }

    /// Number of rows for `filter` under the current instance filter and search (for the segmented control).
    public func count(for filter: RoleFilter) -> Int {
        searchedItems.reduce(0) { $0 + (filter.includes($1.mergeRequest.roles) ? 1 : 0) }
    }

    /// Non-empty sections for the current filters, in display order, with collapse state.
    public var sections: [MergeRequestSection] { allSections.filter { !$0.items.isEmpty } }

    /// All three sections (possibly empty) for the current filters.
    public var allSections: [MergeRequestSection] {
        let items = filteredItems
        return AttentionSection.allCases.map { section in
            MergeRequestSection(section: section, items: items.filter { $0.section == section }, isCollapsed: collapsedSections.contains(section))
        }
    }

    /// Rows a keyboard user can move through: `sections` without collapsed ones, flattened.
    public var visibleItems: [MergeRequestItem] {
        sections.filter { !$0.isCollapsed }.flatMap(\.items)
    }

    /// The visible row `offset` steps away from `key` (clamped). With `key == nil`, the first
    /// (offset > 0) or last (offset < 0) row. For up/down keyboard navigation.
    public func visibleItem(from key: MergeRequestKey?, offset: Int) -> MergeRequestItem? {
        let items = visibleItems
        guard !items.isEmpty else { return nil }
        guard let key, let index = items.firstIndex(where: { $0.id == key }) else {
            return offset >= 0 ? items.first : items.last
        }
        return items[min(max(index + offset, 0), items.count - 1)]
    }

    /// The row for `key` among all rows.
    public func item(for key: MergeRequestKey) -> MergeRequestItem? { allItems.first { $0.id == key } }

    /// "Needs attention" rows across all enabled instances (ignores filters and search).
    public var attentionItems: [MergeRequestItem] { allItems.filter { $0.section == .needsAttention } }

    /// Size of "Needs attention" across all enabled instances.
    public var attentionCount: Int { attentionItems.count }

    /// "Needs attention" rows whose reasons include a review request.
    public var reviewRequestCount: Int {
        attentionItems.filter { $0.attention.reasons.contains(where: \.isReviewRequest) }.count
    }

    /// Nothing needs attention, but data is loaded (for an "all caught up" line above other sections).
    public var isAttentionClear: Bool { hasAnyData && attentionCount == 0 }

    /// At least one enabled instance has data (fresh or stale).
    public var hasAnyData: Bool { enabledInstances.contains { snapshots[$0.id] != nil } }

    /// Oldest `fetchedAt` among enabled instances with data — the honest "Updated …" for the header.
    public var lastUpdatedAt: Date? {
        enabledInstances.compactMap { snapshots[$0.id]?.fetchedAt }.min()
    }

    /// What the popover body shows.
    public var content: PopoverContent {
        if !hasLoadedInstances { return .loading }
        if instances.isEmpty { return .onboarding }
        let enabled = enabledInstances
        if enabled.isEmpty { return .noEnabledInstances }
        if !hasAnyData {
            let errors = enabled.compactMap { status(for: $0.id).error }
            if errors.count == enabled.count, let first = errors.first(where: \.isAuthenticationProblem) ?? errors.first {
                return .failed(first)
            }
            return .loading
        }
        if instanceScopedItems.isEmpty { return .allClear }
        if filteredItems.isEmpty {
            return isSearching ? .noResults(query: searchText.trimmingCharacters(in: .whitespacesAndNewlines)) : .emptyFilter(roleFilter)
        }
        return .list
    }

    /// The menu bar item state (respects `settings.badgeMode`).
    public var badge: MenuBarBadge {
        if needsOnboarding {
            return MenuBarBadge(style: .setup, count: nil, accessibilityLabel: "GitLab Menubar, not connected",
                                help: "GitLab Menubar — connect a GitLab instance")
        }
        let count: Int? = switch settings.badgeMode {
        case .attentionCount: attentionCount
        case .reviewRequestsOnly: reviewRequestCount
        case .hidden: nil
        }
        let shown = (count ?? 0) > 0 ? count : nil
        let enabled = enabledInstances
        let errors = enabled.compactMap { status(for: $0.id).error }
        if !enabled.isEmpty, errors.count == enabled.count {
            if errors.contains(where: \.isAuthenticationProblem) {
                return MenuBarBadge(style: .needsToken, count: shown, accessibilityLabel: "GitLab Menubar, token problem",
                                    help: "GitLab Menubar — a token needs attention")
            }
            return MenuBarBadge(style: .offline, count: shown, accessibilityLabel: "GitLab Menubar, GitLab unreachable",
                                help: "GitLab Menubar — GitLab is unreachable. Are you on the VPN?")
        }
        let attention = attentionCount
        let label = attention == 0 ? "nothing needs your attention"
            : attention == 1 ? "1 merge request needs your attention"
            : "\(attention) merge requests need your attention"
        return MenuBarBadge(style: shown == nil ? .normal : .attention, count: shown,
                            accessibilityLabel: "GitLab Menubar, " + label, help: "GitLab Menubar — " + label)
    }

    /// True when the instance shows data that is outdated (last refresh failed, or older than `staleAfter`).
    public func isStale(instanceID: UUID, now: Date = .now) -> Bool {
        guard let snapshot = snapshots[instanceID] else { return false }
        if status(for: instanceID).error != nil { return true }
        return now.timeIntervalSince(snapshot.fetchedAt) > staleAfter
    }

    /// Summary for one instance.
    public func summary(for instanceID: UUID, now: Date = .now) -> InstanceSummary? {
        guard let instance = instances.first(where: { $0.id == instanceID }) else { return nil }
        let status = status(for: instanceID)
        let snapshot = snapshots[instanceID]
        let stale = isStale(instanceID: instanceID, now: now)
        let items = allItems.filter { $0.instance.id == instanceID }
        let expiry = tokenExpiries[instanceID]
        let health: InstanceHealth
        if !instance.isEnabled { health = .disabled }
        else if let error = status.error {
            health = error.isAuthenticationProblem ? .authProblem : error.isConnectivityProblem ? .offline : .error
        } else if expiry?.status(now: now) == .expired { health = .authProblem }
        else if snapshot == nil { health = .loading }
        else if stale { health = .stale }
        else { health = .ok }
        return InstanceSummary(
            instance: instance, status: status, user: snapshot?.user ?? instance.user,
            lastUpdatedAt: snapshot?.fetchedAt, isStale: stale, health: health,
            mergeRequestCount: items.count, attentionCount: items.filter { $0.section == .needsAttention }.count,
            gitLabVersion: snapshot?.gitLabVersion, tokenExpiry: expiry,
            tokenExpiryStatus: expiry?.status(now: now) ?? .noExpiry
        )
    }

    /// Summaries for all instances, in display order.
    public func instanceSummaries(now: Date = .now) -> [InstanceSummary] {
        instances.compactMap { summary(for: $0.id, now: now) }
    }

    /// Banners for enabled instances, most severe first: failures (unreachable with stale data,
    /// token problems, other errors) and token expiry.
    public func notices(now: Date = .now) -> [StatusNotice] {
        var result: [StatusNotice] = []
        for instance in enabledInstances {
            let dataAsOf = snapshots[instance.id]?.fetchedAt
            if let error = status(for: instance.id).error, error != .cancelled {
                let kind: StatusNotice.Kind = error.isConnectivityProblem ? .unreachable
                    : error.isAuthenticationProblem ? .authentication : .error
                var message = error.explanation
                if dataAsOf != nil { message += " Showing the last known data." }
                result.append(StatusNotice(instanceID: instance.id, instanceName: instance.name, kind: kind,
                                           severity: error.isAuthenticationProblem ? .error : .warning,
                                           title: error.title, message: message, action: error.recovery, dataAsOf: dataAsOf))
            }
            switch tokenExpiries[instance.id]?.status(now: now) {
            case .expired?:
                if status(for: instance.id).error?.isAuthenticationProblem != true {
                    result.append(StatusNotice(instanceID: instance.id, instanceName: instance.name, kind: .tokenExpired,
                                               severity: .error, title: "Token expired",
                                               message: "The access token for \(instance.name) has expired. Create a new one and enter it in Settings.",
                                               action: .updateToken, dataAsOf: dataAsOf))
                }
            case .expiringSoon(let days)?:
                let when = days == 1 ? "tomorrow" : "in \(days) days"
                result.append(StatusNotice(instanceID: instance.id, instanceName: instance.name, kind: .tokenExpiringSoon,
                                           severity: .info, title: "Token expires \(when)",
                                           message: "Create a new token for \(instance.displayHost) before it stops working.",
                                           action: .updateToken, dataAsOf: nil))
            default:
                break
            }
        }
        return result.enumerated().sorted { a, b in
            a.element.severity != b.element.severity ? a.element.severity > b.element.severity : a.offset < b.offset
        }.map(\.element)
    }

    // MARK: Intents (called by views)

    /// Starts the backend once. Idempotent.
    public func start() {
        guard !hasStarted else { return }
        hasStarted = true
        backend.start(model: self)
    }

    /// Refresh now without waiting (Cmd-R, refresh button).
    public func refreshNow() {
        Task { await backend.refreshNow() }
    }

    /// Refresh now and wait until it finished.
    public func refresh() async {
        await backend.refreshNow()
    }

    /// Call when the popover appears; the backend refreshes if data is older than ~15 s.
    public func popoverDidOpen() {
        backend.popoverDidOpen()
    }

    /// Live validation of a base URL + token (add/edit sheet). Nothing is saved.
    public func validate(baseURL: URL, token: String) async throws(GitLabError) -> TokenValidation {
        try await backend.validate(baseURL: baseURL, token: token)
    }

    /// Adds an instance (validates, stores the token, starts fetching). Returns the new instance.
    @discardableResult
    public func addInstance(name: String, baseURL: URL, token: String) async throws(GitLabError) -> GitLabInstance {
        try await backend.addInstance(name: name, baseURL: baseURL, token: token)
    }

    /// Saves name / base URL / enabled changes of an instance and, with a non-empty `token`, a new
    /// token — validated together and applied atomically (see `AppBackend.updateInstance`).
    public func updateInstance(_ instance: GitLabInstance, token: String? = nil) async throws(GitLabError) {
        let token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        try await backend.updateInstance(instance, token: token?.isEmpty == false ? token : nil)
    }

    /// Enables or disables an instance.
    public func setInstanceEnabled(_ instanceID: UUID, _ isEnabled: Bool) async throws(GitLabError) {
        guard var instance = instances.first(where: { $0.id == instanceID }), instance.isEnabled != isEnabled else { return }
        instance.isEnabled = isEnabled
        try await backend.updateInstance(instance, token: nil)
    }

    /// Removes an instance with its token and cached data.
    public func removeInstance(id: UUID) async {
        await backend.removeInstance(id: id)
    }

    /// Asks macOS for notification permission. Ignored while a request is in flight; the outcome
    /// ends up in `notificationAuthorization` and `notificationPermissionRequest`.
    public func requestNotificationPermission() async {
        guard !isRequestingNotificationPermission else { return }
        beginNotificationPermissionRequest()
        await backend.requestNotificationPermission()
        // A backend that reported nothing leaves no spinner behind.
        if isRequestingNotificationPermission { notificationPermissionRequest = .idle }
    }

    /// Re-reads the system notification permission (e.g. when the Settings window becomes active
    /// again: the user may have changed it in System Settings).
    public func refreshNotificationAuthorization() async {
        await backend.refreshNotificationAuthorization()
    }

    /// Posts a sample notification.
    public func sendTestNotification() async {
        await backend.sendTestNotification()
    }

    /// Mutates settings in place (persisted + forwarded to the backend once).
    public func updateSettings(_ change: (inout AppSettings) -> Void) {
        var copy = settings
        change(&copy)
        settings = copy
    }

    /// Whether `section` is collapsed.
    public func isCollapsed(_ section: AttentionSection) -> Bool { collapsedSections.contains(section) }

    /// Collapses or expands `section`.
    public func toggleCollapsed(_ section: AttentionSection) {
        if collapsedSections.contains(section) { collapsedSections.remove(section) } else { collapsedSections.insert(section) }
    }

    /// Clears the search text.
    public func clearSearch() { searchText = "" }

    /// Executes a recovery action from a banner/error view. Returns what the UI still has to do
    /// (open the Settings window or System Settings).
    @discardableResult
    public func perform(_ action: RecoveryAction, instanceID: UUID? = nil) -> RecoveryOutcome {
        switch action {
        case .none:
            return .handled
        case .retry, .retryLater:
            refreshNow()
            return .handled
        case .updateToken:
            requestSettings(tab: .instances, instanceID: instanceID, intent: instanceID == nil ? .show : .updateToken)
            return .openSettingsWindow
        case .editInstance:
            requestSettings(tab: .instances, instanceID: instanceID, intent: instanceID == nil ? .show : .editInstance)
            return .openSettingsWindow
        case .addInstance:
            requestSettings(tab: .instances, intent: .addInstance)
            return .openSettingsWindow
        case .openSettings:
            requestSettings(tab: .general)
            return .openSettingsWindow
        case .openSystemNotificationSettings:
            return .openSystemNotificationSettings
        }
    }

    /// Asks the Settings window to show `tab` (and optionally a sheet for `instanceID`).
    public func requestSettings(tab: SettingsTab, instanceID: UUID? = nil, intent: SettingsRequest.Intent = .show) {
        settingsRequest = SettingsRequest(tab: tab, instanceID: instanceID, intent: intent)
    }

    /// Returns and clears the pending settings request.
    @discardableResult
    public func consumeSettingsRequest() -> SettingsRequest? {
        defer { settingsRequest = nil }
        return settingsRequest
    }

    // MARK: Backend entry points (called by AppBackend implementations only)

    /// Publishes the instance list. Drops snapshots/status/expiry of removed instances.
    public func setInstances(_ instances: [GitLabInstance]) {
        self.instances = instances
        hasLoadedInstances = true
        let ids = Set(instances.map(\.id))
        snapshots = snapshots.filter { ids.contains($0.key) }
        statuses = statuses.filter { ids.contains($0.key) }
        tokenExpiries = tokenExpiries.filter { ids.contains($0.key) }
        if let filter = instanceFilter, !ids.contains(filter) { instanceFilter = nil }
        rebuildItems()
    }

    /// A refresh of `snapshot.instanceID` succeeded: store data, mark status ok, stop refreshing.
    public func apply(_ snapshot: InstanceSnapshot) {
        snapshots[snapshot.instanceID] = snapshot
        var status = status(for: snapshot.instanceID)
        status.loadState = .ok
        status.isRefreshing = false
        status.lastSuccessAt = snapshot.fetchedAt
        status.lastAttemptAt = max(status.lastAttemptAt ?? snapshot.fetchedAt, snapshot.fetchedAt)
        status.consecutiveFailures = 0
        statuses[snapshot.instanceID] = status
        rebuildItems()
    }

    /// Shows persisted snapshots from the last launch (status is left untouched).
    public func restoreCachedSnapshots(_ snapshots: [InstanceSnapshot]) {
        for snapshot in snapshots { self.snapshots[snapshot.instanceID] = snapshot }
        rebuildItems()
    }

    /// A refresh of `instanceID` started. `neverLoaded` becomes `loading`.
    public func beginRefresh(instanceID: UUID, at date: Date = .now) {
        var status = status(for: instanceID)
        status.isRefreshing = true
        status.lastAttemptAt = date
        if status.loadState == .neverLoaded { status.loadState = .loading }
        statuses[instanceID] = status
    }

    /// A refresh of `instanceID` failed. Keeps existing data (shown as stale). `.cancelled` only
    /// stops the refreshing flag.
    public func fail(instanceID: UUID, error: GitLabError, at date: Date = .now) {
        var status = status(for: instanceID)
        status.isRefreshing = false
        if error == .cancelled {
            if status.loadState == .loading, snapshots[instanceID] == nil { status.loadState = .neverLoaded }
            statuses[instanceID] = status
            return
        }
        status.loadState = .failed(error)
        status.lastAttemptAt = date
        status.consecutiveFailures += 1
        statuses[instanceID] = status
        rebuildItems()
    }

    /// Forgets data, status and token expiry of `instanceID` (it now points at another server).
    public func resetInstanceData(_ instanceID: UUID) {
        snapshots[instanceID] = nil
        statuses[instanceID] = nil
        tokenExpiries[instanceID] = nil
        rebuildItems()
    }

    /// Sets a status directly (escape hatch; prefer the specific entry points).
    public func setStatus(_ status: InstanceStatus, for instanceID: UUID) {
        statuses[instanceID] = status
        rebuildItems()
    }

    /// Records the token expiry of an instance (nil = unknown/clear).
    public func setTokenExpiry(_ info: TokenExpiryInfo?, for instanceID: UUID) {
        tokenExpiries[instanceID] = info
    }

    /// Records the system notification permission. A settled permission (anything but
    /// `.notDetermined`) clears the notice of an earlier refused or undecided request.
    public func setNotificationAuthorization(_ authorization: NotificationAuthorization) {
        notificationAuthorization = authorization
        if authorization != .notDetermined, notificationPermissionRequest != .requesting {
            notificationPermissionRequest = .idle
        }
    }

    /// A permission request started (the intent calls this itself; previews may call it directly).
    public func beginNotificationPermissionRequest() {
        notificationPermissionRequest = .requesting
    }

    /// A permission request finished: records the resulting permission and, when macOS refused
    /// without asking or nothing was decided, keeps that for the Settings notice.
    /// `appLocation` is where the running app lives (part of the explanation of a refusal).
    public func finishNotificationPermissionRequest(_ result: NotificationPermissionResult, appLocation: AppInstallLocation) {
        notificationAuthorization = result.status
        notificationPermissionRequest = switch result.outcome {
        case .decided: .idle
        case .refusedWithoutAsking: .refusedWithoutAsking(NotificationPermissionRefusal(errorMessage: result.errorMessage, appLocation: appLocation))
        case .undecided: .undecided
        }
    }

    /// Replaces settings from the backend side (e.g. launch-at-login registration failed and was
    /// reverted). Persists, but does NOT call `settingsDidChange` again.
    public func applySettingsFromBackend(_ settings: AppSettings) {
        suppressSettingsCallback = true
        defer { suppressSettingsCallback = false }
        self.settings = settings
    }

    // MARK: Private

    private func rebuildItems() {
        var items: [MergeRequestItem] = []
        for instance in instances where instance.isEnabled {
            guard let snapshot = snapshots[instance.id] else { continue }
            let stale = statuses[instance.id]?.error != nil
            for mr in snapshot.mergeRequests {
                items.append(MergeRequestItem(mergeRequest: mr, instance: instance, currentUser: snapshot.user, isStale: stale))
            }
        }
        allItems = AttentionClassifier.sorted(items)
    }
}
