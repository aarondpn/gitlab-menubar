import SwiftUI

/// Square icon-only button: quiet at rest, soft fill on hover/press. Always pair with `.help`
/// and an accessibility label.
struct IconButtonStyle: ButtonStyle {
    var diameter: CGFloat = Metrics.iconButton

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, diameter: diameter)
    }
}

private struct IconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let diameter: CGFloat
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(isHovered && isEnabled ? .primary : .secondary)
            .frame(minWidth: diameter, minHeight: diameter)
            .background(shape.fill(Color.primary.opacity(fillOpacity)))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isHovered = $0 }
    }

    private var fillOpacity: Double {
        guard isEnabled else { return 0 }
        if configuration.isPressed { return 0.14 }
        return isHovered ? 0.08 : 0
    }
}

/// Text-only button for low-emphasis actions (footer "Quit").
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButtonBody(configuration: configuration)
    }
}

private struct QuietButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        configuration.label
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xxs)
            .background(shape.fill(Color.primary.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.08 : 0)))
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }
}
