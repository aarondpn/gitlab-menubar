import Foundation

/// Named fixture states for previews, `--demo` and snapshot rendering.
public enum PreviewScenario: String, CaseIterable, Hashable, Sendable, Identifiable {
    /// Two instances, all loaded, every row state.
    case populated
    /// Only the primary instance (no instance filter).
    case populatedSingleInstance
    /// First load in progress, no data yet.
    case loading
    /// Loaded, zero open MRs.
    case allClear
    /// Loaded, nothing needs attention, but there are open MRs (waiting and drafts).
    case allCaughtUp
    /// Only own MRs and the "To review" filter selected: the role filter matches nothing
    /// (`PopoverContent.emptyFilter(.toReview)`).
    case emptyFilter
    /// No instance configured.
    case onboarding
    /// Primary instance unreachable (VPN down), showing 25-minute-old data.
    case unreachableStale
    /// Primary instance unreachable and nothing cached.
    case unreachableNoData
    /// Primary instance token rejected (401), showing 2-hour-old data.
    case tokenInvalid
    /// Primary instance OK, token expires in 3 days.
    case tokenExpiringSoon
    /// Primary OK, secondary unreachable with stale data.
    case multipleInstancesOneFailing
    /// Populated (one instance), notifications turned off in System Settings.
    case notificationsDenied
    /// Populated (one instance), a notification permission request waiting for macOS.
    case notificationsRequesting
    /// Populated (one instance), macOS refused the permission request without asking; the app runs
    /// from /Applications (so a duplicate copy is the likely cause).
    case notificationsRefused
    /// Like `notificationsRefused`, but the app runs from ~/Downloads.
    case notificationsRefusedOutsideApplications

    public var id: String { rawValue }

    /// Human-readable name.
    public var title: String {
        switch self {
        case .populated: "Populated"
        case .populatedSingleInstance: "Populated (one instance)"
        case .loading: "Loading"
        case .allClear: "All clear"
        case .allCaughtUp: "All caught up"
        case .emptyFilter: "Nothing to review (filter)"
        case .onboarding: "Onboarding"
        case .unreachableStale: "Unreachable, stale data"
        case .unreachableNoData: "Unreachable, no data"
        case .tokenInvalid: "Token invalid"
        case .tokenExpiringSoon: "Token expiring soon"
        case .multipleInstancesOneFailing: "Two instances, one failing"
        case .notificationsDenied: "Notifications denied"
        case .notificationsRequesting: "Notification permission requested"
        case .notificationsRefused: "Notifications refused by macOS"
        case .notificationsRefusedOutsideApplications: "Notifications refused by macOS (outside Applications)"
        }
    }
}

/// Fully offline backend on `Fixtures`. Used by SwiftUI previews, `--demo` and snapshot rendering.
///
/// With `simulatesLatency` the flows are clickable: refresh/validate/add take a short moment, the
/// loading scenario finishes after ~1.5 s, and the failing scenarios keep failing on refresh.
/// Validation rules (demo): a token shorter than 8 characters or containing "invalid" -> unauthorized,
/// containing "scope" -> missing read_api, a host containing "unreachable" or "vpn" -> unreachable.
@MainActor
public final class PreviewBackend: AppBackend {
    public let scenario: PreviewScenario
    public let simulatesLatency: Bool
    private weak var model: AppModel?
    private let now: Date
    private var instances: [GitLabInstance] = []
    private var failing: [UUID: GitLabError] = [:]
    private var isRefreshing = false

    /// Creates the backend. `now` anchors fixture dates (pass a fixed date for deterministic output).
    public init(scenario: PreviewScenario = .populated, simulatesLatency: Bool = true, now: Date = .now) {
        self.scenario = scenario
        self.simulatesLatency = simulatesLatency
        self.now = now
    }

    public func start(model: AppModel) {
        self.model = model
        let primary = Fixtures.primaryInstance
        let secondary = Fixtures.secondaryInstance
        model.setNotificationAuthorization(.authorized)

        switch scenario {
        case .populated:
            instances = [primary, secondary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
            model.apply(Fixtures.secondarySnapshot(now: now))
            model.setTokenExpiry(TokenExpiryInfo(expiresAt: now.addingTimeInterval(120 * 86_400), checkedAt: now), for: primary.id)
        case .populatedSingleInstance:
            instances = [primary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
        case .loading:
            instances = [primary]
            model.setInstances(instances)
            model.beginRefresh(instanceID: primary.id, at: now)
            if simulatesLatency {
                Task { [weak self] in
                    await self?.pause(1.5)
                    self?.model?.apply(Fixtures.primarySnapshot(now: .now, fetchedAt: .now))
                }
            }
        case .allClear, .allCaughtUp, .emptyFilter:
            instances = [primary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now, mergeRequests: primaryMergeRequests(now: now)))
            if scenario == .emptyFilter { model.roleFilter = .toReview }
        case .onboarding:
            instances = []
            model.setNotificationAuthorization(.notDetermined)
            model.setInstances([])
        case .unreachableStale:
            instances = [primary]
            failing[primary.id] = .unreachable(detail: "The request timed out.")
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now, fetchedAt: now.addingTimeInterval(-25 * 60)))
            fail(primary.id, times: 3)
        case .unreachableNoData:
            instances = [primary]
            failing[primary.id] = .unreachable(detail: "A server with the specified hostname could not be found.")
            model.setInstances(instances)
            fail(primary.id, times: 1)
        case .tokenInvalid:
            instances = [primary]
            failing[primary.id] = .unauthorized
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now, fetchedAt: now.addingTimeInterval(-2 * 3600)))
            fail(primary.id, times: 1)
        case .tokenExpiringSoon:
            instances = [primary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
            model.setTokenExpiry(TokenExpiryInfo(expiresAt: now.addingTimeInterval(3 * 86_400 - 3600), checkedAt: now), for: primary.id)
        case .multipleInstancesOneFailing:
            instances = [primary, secondary]
            failing[secondary.id] = .unreachable(detail: "Could not connect to the server.")
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
            model.apply(Fixtures.secondarySnapshot(now: now, fetchedAt: now.addingTimeInterval(-40 * 60)))
            fail(secondary.id, times: 2)
        case .notificationsDenied:
            instances = [primary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
            model.setNotificationAuthorization(.denied)
        case .notificationsRequesting, .notificationsRefused, .notificationsRefusedOutsideApplications:
            instances = [primary]
            model.setInstances(instances)
            model.apply(Fixtures.primarySnapshot(now: now))
            startNotificationScenario(model)
        }
    }

    public func refreshNow() async {
        guard let model, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let targets = instances.filter(\.isEnabled)
        for instance in targets { model.beginRefresh(instanceID: instance.id) }
        await pause(0.8)
        for instance in targets {
            if let error = failing[instance.id] {
                model.fail(instanceID: instance.id, error: error)
            } else {
                model.apply(snapshot(for: instance))
            }
        }
    }

    public func popoverDidOpen() {
        guard simulatesLatency, let model, let updated = model.lastUpdatedAt, Date.now.timeIntervalSince(updated) > 15 else { return }
        Task { await refreshNow() }
    }

    public func validate(baseURL: URL, token: String) async throws(GitLabError) -> TokenValidation {
        let baseURL = try GitLabInstance.validatedBaseURL(from: baseURL.absoluteString)
        await pause(0.6)
        let host = baseURL.host()?.lowercased() ?? ""
        if host.contains("unreachable") || host.contains("vpn") { throw .unreachable(detail: "Could not connect to the server.") }
        let lowered = token.lowercased()
        if token.count < 8 || lowered.contains("invalid") { throw .unauthorized }
        var validation = Fixtures.tokenValidation(for: baseURL)
        if lowered.contains("scope") { validation.scopes = ["read_user"] }
        if lowered.contains("expir") { validation.expiresAt = Date.now.addingTimeInterval(2 * 86_400) }
        return validation
    }

    public func addInstance(name: String, baseURL: URL, token: String) async throws(GitLabError) -> GitLabInstance {
        let baseURL = try GitLabInstance.validatedBaseURL(from: baseURL.absoluteString)
        let validation = try await validate(baseURL: baseURL, token: token)
        guard validation.hasRequiredScope else { throw .insufficientScope }
        let instance = GitLabInstance(name: name.isEmpty ? (baseURL.host() ?? "GitLab") : name, baseURL: baseURL, user: validation.user)
        instances.append(instance)
        model?.setInstances(instances)
        model?.setTokenExpiry(validation.expiryInfo(), for: instance.id)
        model?.beginRefresh(instanceID: instance.id)
        await pause(0.5)
        model?.apply(snapshot(for: instance))
        return instance
    }

    public func updateInstance(_ instance: GitLabInstance, token: String?) async throws(GitLabError) {
        guard let existing = instances.first(where: { $0.id == instance.id }) else { return }
        var updated = instance
        updated.baseURL = try GitLabInstance.validatedBaseURL(from: instance.baseURL.absoluteString)
        var validation: TokenValidation?
        if updated.baseURL != existing.baseURL || token != nil {
            // The demo has no stored token: an unchanged token is "valid".
            let result = try await validate(baseURL: updated.baseURL, token: token ?? "stored-demo-token")
            guard result.hasRequiredScope else { throw .insufficientScope }
            validation = result
            updated.user = result.user
        } else {
            await pause(0.3)
        }
        guard let index = instances.firstIndex(where: { $0.id == instance.id }) else { return }
        instances[index] = updated
        model?.setInstances(instances)
        if let validation {
            failing[instance.id] = nil
            model?.setTokenExpiry(validation.expiryInfo(), for: instance.id)
        }
        if updated.isEnabled, validation != nil || model?.snapshots[instance.id] == nil {
            model?.apply(snapshot(for: updated))
        }
    }

    public func removeInstance(id: UUID) async {
        await pause(0.2)
        instances.removeAll { $0.id == id }
        failing[id] = nil
        model?.setInstances(instances)
    }

    public func settingsDidChange(_ settings: AppSettings) {}

    public func requestNotificationPermission() async {
        await pause(1.2)
        model?.finishNotificationPermissionRequest(permissionResult, appLocation: appLocation)
    }

    public func refreshNotificationAuthorization() async {}

    public func sendTestNotification() async {}

    // MARK: Private

    /// Where the demo app "runs from" (only the refusal scenarios care).
    private var appLocation: AppInstallLocation {
        scenario == .notificationsRefusedOutsideApplications ? Fixtures.downloadedAppLocation : Fixtures.installedAppLocation
    }

    /// What a permission request answers in this scenario.
    private var permissionResult: NotificationPermissionResult {
        switch scenario {
        case .notificationsDenied: NotificationPermissionResult(granted: false, status: .denied)
        case .notificationsRefused, .notificationsRefusedOutsideApplications: Fixtures.refusedPermissionResult
        default: NotificationPermissionResult(granted: true, status: .authorized)
        }
    }

    private func startNotificationScenario(_ model: AppModel) {
        model.setNotificationAuthorization(.notDetermined)
        switch scenario {
        case .notificationsRequesting:
            model.beginNotificationPermissionRequest()
            if simulatesLatency {
                Task { [weak self] in
                    await self?.pause(2)
                    self?.model?.finishNotificationPermissionRequest(NotificationPermissionResult(granted: true, status: .authorized),
                                                                     appLocation: Fixtures.installedAppLocation)
                }
            }
        default:
            model.finishNotificationPermissionRequest(Fixtures.refusedPermissionResult, appLocation: appLocation)
        }
    }

    private func snapshot(for instance: GitLabInstance) -> InstanceSnapshot {
        let date = Date.now
        switch instance.id {
        case Fixtures.primaryInstanceID:
            return Fixtures.primarySnapshot(now: date, fetchedAt: date, mergeRequests: primaryMergeRequests(now: date))
        case Fixtures.secondaryInstanceID:
            return Fixtures.secondarySnapshot(now: date, fetchedAt: date)
        default:
            // A newly added demo instance: reuse the secondary fixtures re-homed to it.
            let user = instance.user ?? Fixtures.meSecondary
            let mrs = Fixtures.secondaryMergeRequests(now: date).map { mr -> MergeRequest in
                var copy = mr
                copy.instanceID = instance.id
                return copy
            }
            return InstanceSnapshot(instanceID: instance.id, user: user, mergeRequests: mrs, fetchedAt: date, gitLabVersion: "17.9.0")
        }
    }

    /// The primary instance's merge requests for this scenario.
    private func primaryMergeRequests(now: Date) -> [MergeRequest] {
        switch scenario {
        case .allClear: []
        case .allCaughtUp: Fixtures.caughtUpMergeRequests(now: now)
        case .emptyFilter: Fixtures.primaryMergeRequests(now: now).filter { !$0.roles.isReviewer }
        default: Fixtures.primaryMergeRequests(now: now)
        }
    }

    private func fail(_ id: UUID, times: Int) {
        guard let model, let error = failing[id] else { return }
        for _ in 0..<times { model.fail(instanceID: id, error: error, at: now) }
    }

    private func pause(_ seconds: Double) async {
        guard simulatesLatency else { return }
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }
}
