import AppKit
import GitLabCore
import SwiftUI

/// Round user avatar. Loads the resolved URL without credentials; shows coloured initials
/// while loading and on any failure.
struct AvatarView: View {
    let user: GitLabUser
    let url: URL?
    var size: CGFloat = Metrics.avatar

    @State private var loaded: NSImage?
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        ZStack {
            if let image = loaded ?? cached {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                InitialsAvatar(user: user, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .task(id: url) {
            guard !isSnapshot, let url else { return }
            loaded = await AvatarCache.shared.image(for: url)
        }
        .accessibilityHidden(true)
    }

    private var cached: NSImage? {
        guard !isSnapshot, let url else { return nil }
        return AvatarCache.shared.cachedImage(for: url)
    }
}

/// Initials on a muted, stable per-user colour.
struct InitialsAvatar: View {
    let user: GitLabUser
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Palette.avatarHues[Self.hueIndex(for: user.username, count: Palette.avatarHues.count)])
            .overlay {
                Text(user.initials)
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(size * 0.1)
            }
    }

    /// FNV-1a over the username: stable across launches (unlike `hashValue`).
    static func hueIndex(for key: String, count: Int) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in key.lowercased().utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Int(hash % UInt32(max(count, 1)))
    }
}
