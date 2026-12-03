import AppKit
import SwiftUI

/// Settings › About.
struct AboutSettingsTab: View {
    var body: some View {
        VStack(spacing: Space.l) {
            Spacer(minLength: 0)
            AppIconImage(size: 96)
            VStack(spacing: Space.xs) {
                Text("GitLab Menubar")
                    .font(.title2.weight(.semibold))
                Text(versionText)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text("Your merge requests, review requests and pipelines — one click away in the menu bar.")
                .font(Typo.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            VStack(alignment: .leading, spacing: Space.s) {
                Label {
                    Text("Read-only: needs only the read_api scope.")
                } icon: {
                    Image(systemName: "lock").frame(width: 16)
                }
                Label {
                    Text("Tokens stay in your Keychain and are only sent to their own server.")
                } icon: {
                    Image(systemName: "key").frame(width: 16)
                }
            }
            .font(Typo.meta)
            .foregroundStyle(.secondary)
            .padding(Space.l)
            .background(CardBackground())
            Spacer(minLength: 0)
            Text("Not affiliated with or endorsed by GitLab Inc.")
                .font(Typo.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        let build = info?["CFBundleVersion"] as? String
        return build.map { "Version \(version) (\($0))" } ?? "Version \(version)"
    }
}

/// The app icon: the bundle's icon inside the .app, the drawn glyph tile elsewhere (previews).
struct AppIconImage: View {
    let size: CGFloat

    var body: some View {
        if Bundle.main.bundleURL.pathExtension == "app" {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            AppGlyphTile(size: size * 0.8)
                .frame(width: size, height: size)
        }
    }
}
