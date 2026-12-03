import AppKit
import SwiftUI

/// Keyboard commands of the popover.
enum PopoverKey {
    case up, down, open, escape, copy, refresh, find, settings
}

/// Weak handle to the popover's window, so views can close it (after opening a link).
final class PopoverWindowHandle {
    weak var window: NSWindow?

    func close() { window?.close() }
}

/// Installs a local key monitor scoped to the popover window. A monitor (rather than
/// `onKeyPress`) keeps arrows/Return working while the search field has focus.
/// Also reports when the window becomes key, i.e. every time the popover opens.
struct PopoverKeyMonitor: NSViewRepresentable {
    let handle: PopoverWindowHandle
    let onKey: (PopoverKey) -> Bool
    let onOpen: () -> Void

    func makeNSView(context: Context) -> KeyMonitorView {
        let view = KeyMonitorView()
        view.handle = handle
        view.onKey = onKey
        view.onOpen = onOpen
        return view
    }

    func updateNSView(_ view: KeyMonitorView, context: Context) {
        view.onKey = onKey
        view.onOpen = onOpen
    }

    static func dismantleNSView(_ view: KeyMonitorView, coordinator: ()) {
        view.stopMonitoring()
    }
}

final class KeyMonitorView: NSView {
    var handle: PopoverWindowHandle?
    var onKey: ((PopoverKey) -> Bool)?
    var onOpen: (() -> Void)?
    private var monitor: Any?
    private var keyObserver: (any NSObjectProtocol)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard let window else { return }
        handle?.window = window
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.process(event) ? nil : event
        }
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onOpen?() }
        }
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
    }

    /// Returns true when the event was handled (and must not be dispatched further).
    private func process(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, let onKey else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags.contains(.command), flags.isDisjoint(with: [.control, .option]) {
            switch characters {
            case "c":
                // Let the text field copy its own selection.
                if let editor = window.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return false }
                return onKey(.copy)
            case "r": return onKey(.refresh)
            case "f": return onKey(.find)
            case ",": return onKey(.settings)
            default: return false
            }
        }
        guard flags.isDisjoint(with: [.command, .control, .option]) else { return false }
        switch event.keyCode {
        case 125: return onKey(.down)
        case 126: return onKey(.up)
        case 36, 76: return onKey(.open)
        case 53: return onKey(.escape)
        default: return false
        }
    }
}
