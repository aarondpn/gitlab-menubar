import GitLabCore
import SwiftUI

/// Semantic tone. Colour in this app only ever carries one of these meanings, and always
/// together with a distinct symbol and a text label/tooltip.
enum Tone: Hashable, Sendable {
    case critical, warning, action, success, progress, neutral

    /// Glyph and text colour.
    var foreground: Color {
        switch self {
        case .critical: Palette.critical
        case .warning: Palette.warning
        case .action: Color.accentColor
        case .success: Palette.success
        case .progress: Palette.progress
        case .neutral: Palette.neutral
        }
    }

    /// Soft background for chips, badges and banners.
    func fill(_ contrast: ColorSchemeContrast) -> Color {
        let strong = contrast == .increased
        switch self {
        case .neutral: return Color.primary.opacity(strong ? 0.12 : 0.07)
        case .action: return Color.accentColor.opacity(strong ? 0.24 : 0.15)
        default: return foreground.opacity(strong ? 0.22 : 0.13)
        }
    }
}

extension ReasonTone {
    var tone: Tone {
        switch self {
        case .critical: .critical
        case .warning: .warning
        case .action: .action
        case .success: .success
        case .progress: .progress
        case .neutral: .neutral
        }
    }
}

extension PipelineStatusFamily {
    var tone: Tone {
        switch self {
        case .success: .success
        case .failed: .critical
        case .running: .progress
        case .pending, .canceled, .skipped, .manual, .unknown: .neutral
        }
    }
}

extension AttentionSection {
    var tone: Tone { self == .needsAttention ? .action : .neutral }

    /// Header glyph: an inbox for the section you work through.
    var headerSymbol: String {
        switch self {
        case .needsAttention: "tray.full.fill"
        case .waitingOnOthers: "hourglass"
        case .drafts: "pencil"
        }
    }
}

extension InstanceHealth {
    var tone: Tone {
        switch self {
        case .ok: .success
        case .loading, .disabled: .neutral
        case .stale, .offline: .warning
        case .authProblem, .error: .critical
        }
    }

    /// A distinct shape per state, so health never relies on colour.
    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .loading: "circle.dashed"
        case .disabled: "pause.circle"
        case .stale: "clock.badge.exclamationmark"
        case .offline: "wifi.exclamationmark"
        case .authProblem: "key.slash"
        case .error: "exclamationmark.circle.fill"
        }
    }

    var title: String {
        switch self {
        case .ok: "Connected"
        case .loading: "Connecting…"
        case .disabled: "Paused"
        case .stale: "Data is out of date"
        case .offline: "Can't reach server"
        case .authProblem: "Token problem"
        case .error: "Error"
        }
    }
}

extension StatusNotice {
    var tone: Tone {
        switch severity {
        case .error: .critical
        case .warning: .warning
        case .info: .progress
        }
    }

    var symbolName: String {
        switch kind {
        case .unreachable: "wifi.exclamationmark"
        case .authentication: "key.slash"
        case .tokenExpiringSoon: "clock.badge.exclamationmark"
        case .tokenExpired: "key.slash"
        case .error: "exclamationmark.triangle.fill"
        }
    }
}

extension GitLabError {
    var symbolName: String {
        if isConnectivityProblem { return "wifi.exclamationmark" }
        if isAuthenticationProblem { return "key.slash" }
        return "exclamationmark.triangle.fill"
    }

    var tone: Tone { isAuthenticationProblem ? .critical : .warning }
}
