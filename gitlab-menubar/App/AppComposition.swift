import Foundation
import GitLabCore
import GitLabServices

/// Composition root: the only place that decides which `AppBackend` drives the app.
enum AppComposition {
    static func makeModel(options: LaunchOptions) -> AppModel {
        if options.isDemo || options.snapshotDirectory != nil {
            // Offline fixtures, settings in memory only: never touches real settings, the
            // Keychain or the network, and writes nothing to disk.
            return AppModel(
                backend: PreviewBackend(scenario: options.demoScenario, simulatesLatency: true),
                settingsStore: .inMemory()
            )
        }
        return AppModel(backend: LiveBackend(), settingsStore: SettingsStore(defaults: .standard))
    }
}
