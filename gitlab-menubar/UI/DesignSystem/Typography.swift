import SwiftUI

/// The type ramp. Built on text styles so the system text size setting applies.
enum Typo {
    /// Empty-state and onboarding titles.
    static let display = Font.title3.weight(.semibold)
    /// Popover title.
    static let headline = Font.headline
    /// Merge request title: the hero of a row.
    static let rowTitle = Font.body.weight(.medium)
    static let body = Font.body
    static let bodyEmphasized = Font.body.weight(.semibold)
    static let callout = Font.callout
    /// Quiet metadata (project, reference, timestamps).
    static let meta = Font.subheadline
    static let metaDigits = Font.subheadline.monospacedDigit()
    /// Reason chips.
    static let chip = Font.subheadline.weight(.semibold)
    /// Section headers.
    static let sectionTitle = Font.subheadline.weight(.semibold)
    /// Segmented role filter.
    static let segment = Font.callout.weight(.medium)
    /// Count badges.
    static let badge = Font.caption.weight(.semibold).monospacedDigit()
    static let caption = Font.caption
    /// Status glyphs in the row's status cluster.
    static let statusGlyph = Font.system(size: 13, weight: .regular)
}
