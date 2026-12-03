import AppKit
import SwiftUI

/// Background of the popover: the system popover material in the app, a faithful solid colour
/// in snapshots (offscreen rendering cannot capture behind-window vibrancy).
struct PopoverSurface: ViewModifier {
    @Environment(\.isSnapshotRendering) private var isSnapshot

    func body(content: Content) -> some View {
        if isSnapshot {
            content.background(Palette.popoverFallback)
        } else {
            content.background(VisualEffectBackground(material: .popover))
        }
    }
}

extension View {
    func popoverSurface() -> some View { modifier(PopoverSurface()) }
}

/// Behind-window vibrancy (NSVisualEffectView).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// Standard card: a soft tinted rounded rectangle with a hairline edge.
struct CardBackground: View {
    var tone: Tone = .neutral
    var radius: CGFloat = Radius.card
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(tone.fill(contrast))
            .overlay(shape.strokeBorder(edge, lineWidth: contrast == .increased ? 1 : 0.5))
    }

    private var edge: Color {
        if tone == .neutral { return Color.primary.opacity(contrast == .increased ? 0.3 : 0.06) }
        return tone.foreground.opacity(contrast == .increased ? 0.6 : 0.2)
    }
}
