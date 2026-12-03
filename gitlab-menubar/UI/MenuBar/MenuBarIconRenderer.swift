import AppKit
import GitLabCore

/// Draws the status item image: the merge glyph plus optional count, as one template image
/// (so it adapts to light/dark menu bars and the pressed highlight automatically).
///
/// What to draw comes from the core badge: `isDimmed` (offline: glyph and count at 40 %) and
/// `mark` (a cut-out "!" for a token problem, "+" during setup).
enum MenuBarIconRenderer {
    static let height: CGFloat = 18
    private static var cache: [String: NSImage] = [:]

    static func image(for badge: MenuBarBadge) -> NSImage {
        let key = badge.style.rawValue + "|" + (badge.countText ?? "")
        if let cached = cache[key] { return cached }
        let image = render(mark: badge.mark, isDimmed: badge.isDimmed, countText: badge.countText)
        image.accessibilityDescription = badge.accessibilityLabel
        cache[key] = image
        return image
    }

    private static func render(mark: MenuBarBadge.Mark?, isDimmed: Bool, countText: String?) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let glyph = NSImage(systemSymbolName: MenuBarBadge.glyphSymbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let glyphSize = glyph?.size ?? NSSize(width: 16, height: 16)
        let hasBadge = mark != nil
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let text = countText.map { NSAttributedString(string: $0, attributes: [.font: font, .foregroundColor: NSColor.black]) }
        let textSize = text?.size() ?? .zero
        let badgeOverhang: CGFloat = hasBadge ? 3.5 : 0
        let gap: CGFloat = text == nil ? 0 : 3
        let size = NSSize(width: ceil(glyphSize.width + badgeOverhang + gap + textSize.width), height: height)
        let alpha: CGFloat = isDimmed ? 0.4 : 1

        let image = NSImage(size: size)
        for scale in [1.0, 2.0] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { continue }
            // Point size first, so the context maps points to pixels at \(scale)x.
            rep.size = size
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            let glyphRect = NSRect(x: 0, y: (size.height - glyphSize.height) / 2, width: glyphSize.width, height: glyphSize.height)
            glyph?.draw(in: glyphRect, from: .zero, operation: .sourceOver, fraction: alpha)
            if hasBadge {
                drawBadge(in: context, center: NSPoint(x: glyphRect.maxX - 0.5, y: glyphRect.maxY - 2.5), plus: mark == .plus)
            }
            if let text {
                let origin = NSPoint(x: glyphRect.maxX + badgeOverhang + gap, y: (size.height - textSize.height) / 2 + 0.5)
                if alpha < 1 {
                    context.cgContext.setAlpha(alpha)
                }
                text.draw(at: origin)
            }
            context.flushGraphics()
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }

    /// A filled dot with a ring of clear space around it and a cut-out mark inside.
    private static func drawBadge(in context: NSGraphicsContext, center: NSPoint, plus: Bool) {
        let ring: CGFloat = 5.2
        let dot: CGFloat = 3.9
        context.compositingOperation = .clear
        NSBezierPath(ovalIn: NSRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2)).fill()
        context.compositingOperation = .sourceOver
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)).fill()
        context.compositingOperation = .clear
        if plus {
            NSBezierPath(rect: NSRect(x: center.x - 2.2, y: center.y - 0.55, width: 4.4, height: 1.1)).fill()
            NSBezierPath(rect: NSRect(x: center.x - 0.55, y: center.y - 2.2, width: 1.1, height: 4.4)).fill()
        } else {
            NSBezierPath(rect: NSRect(x: center.x - 0.6, y: center.y - 0.6, width: 1.2, height: 2.9)).fill()
            NSBezierPath(rect: NSRect(x: center.x - 0.6, y: center.y - 2.4, width: 1.2, height: 1.1)).fill()
        }
        context.compositingOperation = .sourceOver
    }
}
