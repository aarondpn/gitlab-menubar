import AppKit
import GitLabCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    let options = LaunchOptions(arguments: CommandLine.arguments)

    /// The single app model, created on first access (see `AppComposition`).
    private(set) lazy var model: AppModel = AppComposition.makeModel(options: options)

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Start before launching finishes: the backend installs the notification click handler,
        // which must be in place before a click that launched the app is delivered.
        guard options.snapshotDirectory == nil else { return }
        model.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let directory = options.snapshotDirectory {
            let status = SnapshotRenderer.run(SnapshotCatalog.snapshots(), to: directory)
            exit(status)
        }
    }
}
