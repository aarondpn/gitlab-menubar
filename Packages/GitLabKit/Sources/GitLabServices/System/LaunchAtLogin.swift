import Foundation
import ServiceManagement

/// Registers the app as a login item.
@MainActor
protocol LaunchAtLoginControlling: AnyObject {
    /// The real system state (registered, or waiting for approval in System Settings).
    var isEnabled: Bool { get }
    /// Registers or unregisters. Throws when the system refuses.
    func setEnabled(_ enabled: Bool) throws
}

/// `SMAppService.mainApp`. Only meaningful from an app bundle; elsewhere registering throws.
@MainActor
final class SMAppServiceLaunchAtLogin: LaunchAtLoginControlling {
    var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: true
        case .notRegistered, .notFound: false
        @unknown default: false
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
