import SwiftUI

/// Header status line shown under the title.
struct HeaderStatus: Equatable {
    var text: String
    var tone: Tone = .neutral
    var symbol: String?
}

/// Title, freshness, refresh (with progress) and settings.
struct PopoverHeader: View {
    let status: HeaderStatus
    let isRefreshing: Bool
    let canRefresh: Bool
    let onRefresh: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: Space.ml) {
            AppGlyphTile(size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text("Merge Requests")
                    .font(Typo.headline)
                if !status.text.isEmpty {
                    HStack(spacing: 3) {
                        if let symbol = status.symbol {
                            Image(systemName: symbol).imageScale(.small)
                        }
                        Text(status.text)
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                    .font(Typo.meta)
                    .foregroundStyle(status.tone == .neutral ? Palette.neutral : status.tone.foreground)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.m)
            if canRefresh {
                Button(action: onRefresh) {
                    ZStack {
                        Image(systemName: "arrow.clockwise").opacity(isRefreshing ? 0 : 1)
                        if isRefreshing { ProgressView().controlSize(.small).scaleEffect(0.8) }
                    }
                }
                .buttonStyle(IconButtonStyle())
                .allowsHitTesting(!isRefreshing)
                .help(isRefreshing ? "Refreshing…" : "Refresh (⌘R)")
                .accessibilityLabel(isRefreshing ? "Refreshing" : "Refresh")
            }
            Button(action: onSettings) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(IconButtonStyle())
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
        }
        .padding(.leading, Metrics.chromeInset - 2)
        .padding(.trailing, Metrics.controlInset - 2)
        .padding(.top, Space.l)
        .padding(.bottom, Space.ml)
    }
}
