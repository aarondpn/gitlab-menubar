import SwiftUI

/// Motion tokens: short, subtle, and skipped entirely under Reduce Motion.
enum Motion {
    static let standard = Animation.snappy(duration: 0.22)
    static let gentle = Animation.easeInOut(duration: 0.25)
}

/// Runs `body` animated, or immediately when Reduce Motion is on.
func withMotion(_ reduceMotion: Bool, _ animation: Animation = Motion.standard, _ body: () -> Void) {
    if reduceMotion { body() } else { withAnimation(animation, body) }
}
