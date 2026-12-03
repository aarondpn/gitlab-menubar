import Foundation
import GitLabCore

/// Parsed launch arguments.
///
/// - `--demo`: run the normal app on `PreviewBackend` (offline fixtures, simulated latency).
/// - `--demo-scenario <name>`: fixture scenario for `--demo` (a `PreviewScenario` raw value, default `populated`).
/// - `--render-snapshots <dir>`: render every registered snapshot to PNGs in `<dir>` and exit.
struct LaunchOptions: Equatable {
    var isDemo = false
    var demoScenario: PreviewScenario = .populated
    var snapshotDirectory: URL?

    init(arguments: [String]) {
        var iterator = arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--demo":
                isDemo = true
            case "--demo-scenario":
                if let value = iterator.next(), let scenario = PreviewScenario(rawValue: value) {
                    demoScenario = scenario
                    isDemo = true
                }
            case "--render-snapshots":
                if let value = iterator.next() {
                    snapshotDirectory = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
                }
            default:
                continue
            }
        }
    }
}
