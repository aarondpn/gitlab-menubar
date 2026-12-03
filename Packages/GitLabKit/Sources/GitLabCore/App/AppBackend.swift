import Foundation

/// The engine behind `AppModel`: networking, Keychain, persistence of instances, polling,
/// notifications. `LiveBackend` (GitLabServices) is the real one; `PreviewBackend` is offline.
///
/// Contract:
/// - All methods are called on the main actor by `AppModel` intents (never by views directly).
/// - The backend pushes results into the model ONLY through `AppModel`'s "Backend entry points"
///   (`setInstances`, `apply(_:)`, `beginRefresh`, `fail`, ...), on the main actor.
/// - The backend must hold the model weakly (the model owns the backend).
/// - Errors are always `GitLabError`.
@MainActor
public protocol AppBackend: AnyObject {
    /// Called once by `AppModel.start()`. Load persisted instances (call `model.setInstances`, even
    /// with an empty list), restore cached snapshots, read notification authorization, start polling.
    func start(model: AppModel)

    /// Refresh all enabled instances now (user-initiated). Must not overlap a running refresh;
    /// returns when the refresh finished.
    func refreshNow() async

    /// The popover opened. Refresh when data is older than ~15 s.
    func popoverDidOpen()

    /// Checks a base URL + token pair without saving anything. Used for live validation in the add/edit sheet.
    func validate(baseURL: URL, token: String) async throws(GitLabError) -> TokenValidation

    /// Validates, stores the token, persists and publishes the new instance (`setInstances`), then
    /// starts fetching it. Returns the stored instance (with cached user).
    func addInstance(name: String, baseURL: URL, token: String) async throws(GitLabError) -> GitLabInstance

    /// Applies a changed name / base URL / enabled flag and, when `token` is non-nil, a new token
    /// of an existing instance in ONE step, then publishes the list.
    ///
    /// When the base URL or the token changes, the final pair (new or current base URL + new or
    /// stored token) is validated first and must have the required scope. Validation failures
    /// throw and change nothing; a new token is stored only after it validated. A changed base URL
    /// starts the instance over (fresh notification baseline); a validated change triggers a refresh.
    func updateInstance(_ instance: GitLabInstance, token: String?) async throws(GitLabError)

    /// Removes the instance, its token and its cached snapshot, and publishes the list.
    func removeInstance(id: UUID) async

    /// Settings changed (already persisted by the model). Apply interval, launch at login, etc.
    func settingsDidChange(_ settings: AppSettings)

    /// Ask macOS for notification permission and report the result via
    /// `finishNotificationPermissionRequest` (with where the running app lives).
    func requestNotificationPermission() async

    /// Read the current notification permission and report it via `setNotificationAuthorization`.
    func refreshNotificationAuthorization() async

    /// Post a sample notification so the user can check the style.
    func sendTestNotification() async
}
