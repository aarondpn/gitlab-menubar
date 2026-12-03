import AppKit
import SwiftUI

/// Opens the Settings window from a menu bar (LSUIElement) app: activate first, otherwise the
/// window opens behind other apps; then bring it to the front once it exists.
enum SettingsWindowOpener {
    static func open(_ openSettings: OpenSettingsAction) {
        NSApp.activate()
        openSettings()
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            if let window = settingsWindow {
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }
    }

    private static var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }
    }
}
