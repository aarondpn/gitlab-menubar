import SwiftUI

/// The brand mark: the merge glyph on an accent tile.
struct AppGlyphTile: View {
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(Color.accentColor)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
