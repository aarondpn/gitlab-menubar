import AppKit
import Foundation
import Network

/// Sources of "refresh now" signals outside the app: wake from sleep and network path changes.
@MainActor
protocol SystemEventSource: AnyObject {
    /// Starts delivering events. `onWake` fires after the Mac woke up; `onNetworkChange` fires
    /// on every relevant network path change (raw, not debounced: VPN up/down fires bursts,
    /// the scheduler debounces).
    func start(onWake: @escaping @MainActor () -> Void, onNetworkChange: @escaping @MainActor () -> Void)
    func stop()
}

/// `NSWorkspace.didWakeNotification` + `NWPathMonitor`.
@MainActor
final class SystemEventMonitor: SystemEventSource {
    private var wakeObserver: (any NSObjectProtocol)?
    private var pathMonitor: NWPathMonitor?
    private var lastSignature: String?

    func start(onWake: @escaping @MainActor () -> Void, onNetworkChange: @escaping @MainActor () -> Void) {
        stop()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { onWake() }
        }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let signature = Self.signature(of: path)
            Task { @MainActor in self?.pathChanged(signature: signature, onNetworkChange: onNetworkChange) }
        }
        monitor.start(queue: DispatchQueue(label: "GitLabMenubar.network-path"))
        pathMonitor = monitor
    }

    func stop() {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        lastSignature = nil
    }

    private func pathChanged(signature: String, onNetworkChange: @MainActor () -> Void) {
        // The first update only reports the initial state.
        defer { lastSignature = signature }
        guard let lastSignature, lastSignature != signature else { return }
        Log.system.info("Network path changed")
        onNetworkChange()
    }

    /// What counts as a network change: status, the preferred interface type, and the set of
    /// interface TYPES (a VPN adds an "other" interface). Interface names are left out on purpose:
    /// short-lived utun/awdl interfaces come and go without any change in reachability, and each
    /// change resets the back-off. Not logged.
    nonisolated static func signature(of path: NWPath) -> String {
        signature(status: "\(path.status)", interfaceTypes: path.availableInterfaces.map { "\($0.type)" })
    }

    /// Pure core of `signature(of:)`; `interfaceTypes` in preference order.
    nonisolated static func signature(status: String, interfaceTypes: [String]) -> String {
        "\(status)|\(interfaceTypes.first ?? "none")|\(Set(interfaceTypes).sorted().joined(separator: ","))"
    }
}
