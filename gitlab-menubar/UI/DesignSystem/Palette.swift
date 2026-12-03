import AppKit
import SwiftUI

/// Adaptive colours. Each has a light, dark and Increase Contrast variant; text-on-tint pairs
/// are tuned for legibility (system orange/green are too light for text in light mode).
nonisolated enum Palette {
    static let critical = dynamic(light: 0xC4201F, dark: 0xFF6D63, lightHC: 0x990000, darkHC: 0xFF9A93)
    static let warning = dynamic(light: 0xB25600, dark: 0xFFA93A, lightHC: 0x873F00, darkHC: 0xFFC676)
    static let success = dynamic(light: 0x1B8640, dark: 0x4CD472, lightHC: 0x0D6429, darkHC: 0x84E8A0)
    static let progress = dynamic(light: 0x1E6BD0, dark: 0x5EA9FF, lightHC: 0x0B4C9E, darkHC: 0x98C9FF)
    static let neutral = Color(nsColor: .secondaryLabelColor)

    /// Selected segment of the role filter.
    static let segmentSelected = dynamic(light: 0xFFFFFF, dark: 0x636366, lightHC: 0xFFFFFF, darkHC: 0x7C7C80)
    /// Solid stand-in for the popover material in snapshots (the renderer can't capture vibrancy).
    static let popoverFallback = dynamic(light: 0xEDEDEF, dark: 0x262628, lightHC: 0xF4F4F4, darkHC: 0x1C1C1E)

    /// Muted hues for initials avatars: decorative, so kept desaturated to never compete with status colour.
    static let avatarHues: [Color] = [
        dynamic(light: 0x5B63B7, dark: 0x6970C2), dynamic(light: 0x2F7F7A, dark: 0x3A8F89),
        dynamic(light: 0x7A55B0, dark: 0x8762BE), dynamic(light: 0x9A4F6E, dark: 0xA85D7C),
        dynamic(light: 0x4F7393, dark: 0x5B81A3), dynamic(light: 0x6C7445, dark: 0x7A8352),
        dynamic(light: 0x8A6440, dark: 0x98714C), dynamic(light: 0x56606E, dark: 0x66707E),
    ]

    static func dynamic(light: UInt32, dark: UInt32, lightHC: UInt32? = nil, darkHC: UInt32? = nil) -> Color {
        let lightHC = lightHC ?? light
        let darkHC = darkHC ?? dark
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let hex: UInt32 = switch match {
            case .darkAqua?: dark
            case .accessibilityHighContrastAqua?: lightHC
            case .accessibilityHighContrastDarkAqua?: darkHC
            default: light
            }
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}
