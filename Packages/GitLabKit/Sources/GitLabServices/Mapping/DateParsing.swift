import Foundation

/// Parses the date formats GitLab uses. Pure and Sendable (no shared formatter state).
enum DateParsing {
    /// ISO 8601 timestamps, with or without fractional seconds and with any UTC offset
    /// ("2026-12-02T09:02:37Z", "2026-12-02T10:02:37.123+01:00").
    static func timestamp(_ string: String?) -> Date? {
        guard let string = string?.trimmingCharacters(in: .whitespaces), !string.isEmpty else { return nil }
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(string) { return date }
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
        return nil
    }

    /// A calendar day ("2026-12-31") as the start of that day in UTC (when GitLab tokens stop working).
    /// Full timestamps are accepted too.
    static func day(_ string: String?) -> Date? {
        guard let string = string?.trimmingCharacters(in: .whitespaces), !string.isEmpty else { return nil }
        let parts = string.split(separator: "-")
        if parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
            return calendar.date(from: DateComponents(year: year, month: month, day: day))
        }
        return timestamp(string)
    }
}
