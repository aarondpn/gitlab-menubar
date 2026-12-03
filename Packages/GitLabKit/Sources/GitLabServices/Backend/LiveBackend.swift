import AppKit
import Foundation
import GitLabCore

/// The real `AppBackend`: GitLab API, Keychain, snapshot cache, polling, diffing, notifications.
///
/// Concurrency: the backend, the scheduler and all state live on the main actor. Network
/// requests run in `GitLabClient`'s nonisolated async methods (global executor), Keychain access
/// in the `KeychainTokenStore` actor, cache writes in the `FileSnapshotCache` actor. Results come
/// back to the main actor and are pushed into `AppModel` through its backend entry points.
///
/// Setup in the app: create it with `LiveBackend()`, pass it to `AppModel(backend:settingsStore:)`
/// and call `model.start()` in the app delegate's `applicationWillFinishLaunching`: that installs
/// the notification click handler before a click that launched the app is delivered.
@MainActor
public final class LiveBackend: AppBackend {
    /// Everything the backend talks to; replaced by fakes in tests.
    struct Dependencies {
        var transport: any HTTPTransport
        var tokenStore: any TokenStore
        var snapshotCache: any SnapshotCaching
        var notifications: any NotificationService
        var launchAtLogin: any LaunchAtLoginControlling
        var systemEvents: any SystemEventSource
        var clock: ServiceClock
        /// Opens a URL in the default browser (only ever called with URLs that passed `LinkPolicy`).
        var openURL: @MainActor (URL) -> Void
        /// Where the running app lives (explains a refused notification permission request).
        var appLocation: AppInstallLocation = AppIdentity.installLocation
    }

    let dependencies: Dependencies
    weak var model: AppModel?
    /// Configured instances (enabled and disabled), in display order. Mirrors `model.instances`.
    var instances: [GitLabInstance] = []
    /// Persisted per-instance state: the diff baseline snapshot, token expiry, reminder date.
    var records: [UUID: CachedInstanceRecord] = [:]
    /// Optional-field support per instance (reset when the base URL changes).
    var fieldSupport: [UUID: FieldSupport] = [:]
    /// Bumped when an instance's token or base URL changes or it is removed; refresh results
    /// started under an older generation are discarded.
    var generations: [UUID: Int] = [:]
    private var hasStarted = false

    lazy var scheduler = RefreshScheduler(interval: AppSettings.default.refreshInterval.seconds, clock: dependencies.clock) { [weak self] id in
        guard let self else { return .skipped }
        return await self.refreshInstance(id)
    }

    /// The production backend.
    public convenience init() {
        let directory = FileSnapshotCache.defaultDirectory()
            ?? FileManager.default.temporaryDirectory.appending(path: AppIdentity.bundleIdentifier + "-snapshots", directoryHint: .isDirectory)
        self.init(dependencies: Dependencies(
            transport: URLSessionTransport(),
            tokenStore: KeychainTokenStore(),
            snapshotCache: FileSnapshotCache(directory: directory),
            notifications: UserNotificationService(),
            launchAtLogin: SMAppServiceLaunchAtLogin(),
            systemEvents: SystemEventMonitor(),
            clock: .live,
            openURL: { url in NSWorkspace.shared.open(url) }
        ))
    }

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var now: Date { dependencies.clock.now() }

    // MARK: AppBackend

    public func start(model: AppModel) {
        guard !hasStarted else { return }
        hasStarted = true
        self.model = model

        instances = model.settingsStore.loadInstances()
        model.setInstances(instances)

        // Cached data first: the UI is populated instantly and the next fetch is diffed against
        // it, so a relaunch never re-notifies.
        records = dependencies.snapshotCache.loadAll(instanceIDs: Set(instances.map(\.id)))
        model.restoreCachedSnapshots(records.values.compactMap(\.snapshot))
        for (id, record) in records {
            if let expiry = record.tokenExpiry { model.setTokenExpiry(expiry, for: id) }
        }
        Log.backend.info("Started with \(self.instances.count) instance(s), \(self.records.count) cached")

        dependencies.notifications.activate { [weak self] url, instanceID in
            self?.openNotificationLink(url, instanceID: instanceID)
        }
        Task { await self.updateNotificationAuthorization() }

        syncLaunchAtLoginFromSystem()

        scheduler.setInterval(model.settings.refreshInterval.seconds)
        dependencies.systemEvents.start(
            onWake: { [weak self] in self?.scheduler.systemDidWake() },
            onNetworkChange: { [weak self] in self?.scheduler.networkPathChanged() }
        )
        scheduler.start(instanceIDs: enabledIDs)
    }

    public func refreshNow() async {
        // A user-initiated refresh may ask the Keychain again after a denied prompt.
        await dependencies.tokenStore.resetFailures()
        await scheduler.refresh()
    }

    public func popoverDidOpen() {
        guard let model else { return }
        scheduler.popoverDidOpen(dataDates: model.snapshots.mapValues(\.fetchedAt))
        Task { await self.updateNotificationAuthorization() }
    }

    public func settingsDidChange(_ settings: AppSettings) {
        scheduler.setInterval(settings.refreshInterval.seconds)
        applyLaunchAtLogin(settings)
    }

    public func requestNotificationPermission() async {
        let result = await dependencies.notifications.requestAuthorization()
        model?.finishNotificationPermissionRequest(result, appLocation: dependencies.appLocation)
    }

    public func refreshNotificationAuthorization() async {
        await updateNotificationAuthorization()
    }

    public func sendTestNotification() async {
        let status = await dependencies.notifications.authorizationStatus()
        if status == .notDetermined {
            await requestNotificationPermission()
        } else {
            model?.setNotificationAuthorization(status)
        }
        let playSound = model?.settings.notifications.playSound ?? true
        await dependencies.notifications.post(NotificationComposer.testContent(playSound: playSound))
    }

    // MARK: Notification clicks

    /// Opens the link of a clicked notification, but only when `LinkPolicy` accepts it for the
    /// instance it came from (http(s) on that instance's own origin). Anything else is dropped.
    func openNotificationLink(_ url: URL, instanceID: UUID?) {
        guard let instanceID, let instance = instance(instanceID),
              let safe = LinkPolicy.browserURL(url, for: instance) else {
            Log.notifications.notice("Ignored a notification link that is not on its instance's origin")
            return
        }
        dependencies.openURL(safe)
    }

    // MARK: Helpers

    var enabledIDs: Set<UUID> { Set(instances.filter(\.isEnabled).map(\.id)) }

    func instance(_ id: UUID) -> GitLabInstance? { instances.first { $0.id == id } }

    func persistInstances() {
        model?.settingsStore.saveInstances(instances)
        model?.setInstances(instances)
    }

    /// Writes the cached record of `id` (awaited, so writes for one instance stay in order).
    func saveRecord(_ id: UUID) async {
        guard let record = records[id] else { return }
        await dependencies.snapshotCache.save(record, for: id)
    }

    private func updateNotificationAuthorization() async {
        let status = await dependencies.notifications.authorizationStatus()
        model?.setNotificationAuthorization(status)
    }

    // MARK: Launch at login

    /// At launch the system state wins (the user may have removed the login item in System Settings).
    private func syncLaunchAtLoginFromSystem() {
        guard let model else { return }
        let actual = dependencies.launchAtLogin.isEnabled
        guard model.settings.launchAtLogin != actual else { return }
        var settings = model.settings
        settings.launchAtLogin = actual
        model.applySettingsFromBackend(settings)
    }

    private func applyLaunchAtLogin(_ settings: AppSettings) {
        let service = dependencies.launchAtLogin
        guard settings.launchAtLogin != service.isEnabled else { return }
        do {
            try service.setEnabled(settings.launchAtLogin)
            Log.system.info("Launch at login: \(settings.launchAtLogin)")
        } catch {
            Log.system.error("Changing launch at login failed: \(error.localizedDescription, privacy: .public)")
        }
        let actual = service.isEnabled
        guard actual != settings.launchAtLogin, let model else { return }
        var reverted = model.settings
        reverted.launchAtLogin = actual
        model.applySettingsFromBackend(reverted)
    }
}
