import SwiftUI

/// 4-pt spacing scale. Every padding and stack spacing in the UI comes from here.
enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 6
    static let m: CGFloat = 8
    static let ml: CGFloat = 10
    static let l: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
}

/// Corner radii. Always used with `style: .continuous`.
enum Radius {
    static let chip: CGFloat = 5
    static let control: CGFloat = 7
    static let row: CGFloat = 8
    static let card: CGFloat = 10
    static let tile: CGFloat = 6
}

/// Component metrics. Heights are minimums only, so larger text never clips.
enum Metrics {
    static let popoverWidth: CGFloat = 440
    static let popoverMaxHeight: CGFloat = 680
    /// Gap between the popover edge and a row's highlight.
    static let listInset: CGFloat = 6
    /// Content inset inside a row; listInset + rowPaddingH = 16 aligns rows with the header.
    static let rowPaddingH: CGFloat = 10
    static let rowPaddingV: CGFloat = 8
    /// Leading edge of text in the popover chrome (matches the row avatar's leading edge).
    static let chromeInset: CGFloat = 16
    /// Leading edge of boxed controls (search field, segmented filter).
    static let controlInset: CGFloat = 12
    static let avatar: CGFloat = 26
    static let rowColumnGap: CGFloat = 10
    static let timeColumn: CGFloat = 30
    static let pipelineSlot: CGFloat = 16
    static let iconButton: CGFloat = 24
    static let controlHeight: CGFloat = 28
    static let settingsWidth: CGFloat = 620
    static let sheetWidth: CGFloat = 500
}
