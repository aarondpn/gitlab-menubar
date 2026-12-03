import SwiftUI

/// One symbol (+ optional number) of a row's status cluster. Always carries a tooltip and an
/// accessibility label, so its meaning never depends on colour.
struct StatusGlyph: View {
    let symbol: String
    var text: String?
    let tone: Tone
    let help: String

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(Typo.statusGlyph)
            if let text {
                Text(text)
                    .font(Typo.metaDigits)
                    .fontWeight(.medium)
            }
        }
        .foregroundStyle(tone.foreground)
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
    }
}
