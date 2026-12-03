import AppKit
import SwiftUI

/// One image to render for `--render-snapshots`.
struct Snapshot {
    /// File name without extension; the colour scheme is appended ("popover-populated-dark.png").
    let name: String
    let colorScheme: ColorScheme
    /// Point size. A height of 0 means "fit the content's ideal height" at the given width.
    let size: CGSize
    let view: AnyView

    init<Content: View>(_ name: String, colorScheme: ColorScheme, size: CGSize, @ViewBuilder content: () -> Content) {
        self.name = name
        self.colorScheme = colorScheme
        self.size = size
        self.view = AnyView(content())
    }

    var fileName: String { "\(name)-\(colorScheme == .dark ? "dark" : "light").png" }
}

/// Renders SwiftUI views to PNG files via NSHostingView bitmap caching (offscreen window,
/// window background colour, backing scale of the main screen). Generic: what gets rendered is
/// decided by `SnapshotCatalog`.
///
/// Note: `cacheDisplay` does not capture behind-window vibrancy; materials render as their
/// fallback colour. Content inside scroll views renders only the visible part, so give
/// snapshots a size that fits or use height 0 with non-scrolling content.
enum SnapshotRenderer {
    enum Failure: Error, CustomStringConvertible {
        case bitmap(String)
        case encoding(String)
        var description: String {
            switch self {
            case .bitmap(let name): "could not create a bitmap for \(name)"
            case .encoding(let name): "could not encode PNG for \(name)"
            }
        }
    }

    /// Renders all snapshots, prints one line per file, returns a process exit status.
    static func run(_ snapshots: [Snapshot], to directory: URL) -> Int32 {
        do {
            let urls = try render(snapshots, to: directory)
            for url in urls { print("rendered \(url.path)") }
            print("rendered \(urls.count) snapshot(s) to \(directory.path)")
            return 0
        } catch {
            FileHandle.standardError.write(Data("snapshot rendering failed: \(error)\n".utf8))
            return 1
        }
    }

    /// Renders all snapshots into `directory` (created if needed) and returns the written files.
    static func render(_ snapshots: [Snapshot], to directory: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try snapshots.map { snapshot in
            let url = directory.appending(path: snapshot.fileName)
            try png(for: snapshot).write(to: url, options: .atomic)
            return url
        }
    }

    /// PNG data for one snapshot.
    static func png(for snapshot: Snapshot) throws -> Data {
        let appearance = NSAppearance(named: snapshot.colorScheme == .dark ? .darkAqua : .aqua)
        let width = snapshot.size.width
        let fixedHeight: CGFloat? = snapshot.size.height > 0 ? snapshot.size.height : nil

        let root = snapshot.view
            .frame(width: width, height: fixedHeight, alignment: .top)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, snapshot.colorScheme)
            .environment(\.isSnapshotRendering, true)
        let hosting = NSHostingView(rootView: root)
        hosting.appearance = appearance

        var height = fixedHeight ?? max(1, ceil(hosting.fittingSize.height))
        var frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.contentView = hosting
        hosting.frame = frame
        // Let SwiftUI finish its update passes before capturing. Views that size themselves from
        // measured geometry (the popover list) need a few passes to settle.
        for _ in 0..<4 {
            hosting.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.04))
            guard fixedHeight == nil else { continue }
            let fitted = max(1, ceil(hosting.fittingSize.height))
            if fitted != height {
                height = fitted
                frame = NSRect(x: 0, y: 0, width: width, height: height)
                window.setContentSize(frame.size)
                hosting.frame = frame
            }
        }
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()

        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw Failure.bitmap(snapshot.name)
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        window.close()
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw Failure.encoding(snapshot.name)
        }
        return data
    }
}
