import GitLabCore
import SwiftUI

/// The status item: one template image (glyph + count) per `MenuBarBadge`.
/// Reads the model inside `body` so the label tracks changes.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let badge = model.badge
        Image(nsImage: MenuBarIconRenderer.image(for: badge))
            .accessibilityLabel(badge.accessibilityLabel)
            .help(badge.help)
    }
}

/// A miniature menu bar showing the label (Settings › General, snapshots).
struct MenuBarPreview: View {
    let badge: MenuBarBadge
    var dark: Bool?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = dark ?? (scheme == .dark)
        HStack(spacing: Space.ml) {
            Image(systemName: "wifi").opacity(0.55)
            Image(nsImage: MenuBarIconRenderer.image(for: badge))
                .renderingMode(.template)
            Image(systemName: "battery.75percent").opacity(0.55)
        }
        .foregroundStyle(isDark ? Color.white : Color.black.opacity(0.85))
        .padding(.horizontal, Space.ml)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            .fill(isDark ? Color(white: 0.16) : Color(white: 0.93)))
        .overlay(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Menu bar preview: " + badge.accessibilityLabel)
    }
}
