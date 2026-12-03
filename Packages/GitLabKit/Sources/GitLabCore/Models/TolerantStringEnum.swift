import Foundation

/// A string-backed enum that never fails to decode.
///
/// GitLab adds enum values over time. Every enum decoded from the server conforms to this
/// protocol and keeps values it does not know in an `.unknown(String)` case instead of
/// failing the whole response. Encoding writes the raw server value back unchanged.
public protocol TolerantStringEnum: RawRepresentable, Codable, Hashable, Sendable where RawValue == String {
    /// Creates a value from a raw server string. Never fails: unknown strings map to `.unknown`.
    init(rawValue: String)
}

extension TolerantStringEnum {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
