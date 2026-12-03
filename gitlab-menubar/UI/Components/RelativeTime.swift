import Foundation

/// Relative timestamp formatting. Callers pass "now" from `EnvironmentValues.referenceDate`.
enum RelativeTime {
    /// Compact column form: "now", "12m", "3h", "2d", "Mar 4".
    static func compact(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        case ..<(7 * 86_400): return "\(Int(seconds / 86_400))d"
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    /// Phrase for sentences: "just now", "1 min ago", "25 min ago", "2 hr ago", "3 days ago".
    static func phrase(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<45: return "just now"
        case ..<3600:
            let minutes = max(1, Int((seconds / 60).rounded()))
            return "\(minutes) min ago"
        case ..<86_400:
            let hours = Int(seconds / 3600)
            return "\(hours) hr ago"
        default:
            let days = Int(seconds / 86_400)
            return days == 1 ? "yesterday" : "\(days) days ago"
        }
    }

    /// Spoken form for VoiceOver: "12 minutes ago".
    static func spoken(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 45 { return "just now" }
        return spokenFormatter.localizedString(for: date, relativeTo: now)
    }

    /// Full date for tooltips.
    static func absolute(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private static let spokenFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}
