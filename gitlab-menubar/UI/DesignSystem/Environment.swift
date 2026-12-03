import SwiftUI

extension EnvironmentValues {
    /// True while `SnapshotRenderer` draws offscreen: no network, no materials, no looping animation.
    @Entry var isSnapshotRendering: Bool = false
    /// "Now" for relative timestamps. One clock at the popover root ticks it; rows never run timers.
    @Entry var referenceDate: Date = .now
}
