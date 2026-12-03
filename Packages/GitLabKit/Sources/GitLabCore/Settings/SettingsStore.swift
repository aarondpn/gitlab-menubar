import Foundation

/// Persists settings, instances and small UI state as JSON in an injectable `UserDefaults`
/// (or only in memory, see `inMemory()`). Tokens are never stored here (Keychain only).
public final class SettingsStore: @unchecked Sendable {
    /// UserDefaults keys.
    public enum Key {
        public static let settings = "settings.v1"
        public static let instances = "instances.v1"
        public static let collapsedSections = "ui.collapsedSections.v1"
    }


    /// The backing defaults; nil for an in-memory store.
    public let defaults: UserDefaults?
    private let memoryLock = NSLock()
    private var memory: [String: Data] = [:]
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// Creates a store on `defaults` (`.standard` in the real app).
    public convenience init(defaults: UserDefaults = .standard) {
        self.init(backing: defaults)
    }

    private init(backing defaults: UserDefaults?) {
        self.defaults = defaults
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// A store that keeps everything in memory and writes nothing to disk (previews, `--demo`,
    /// snapshot rendering, tests).
    public static func inMemory() -> SettingsStore {
        SettingsStore(backing: nil)
    }

    /// A store on a scratch `UserDefaults` suite that is wiped on creation (tests of the real
    /// persistence). Never touches the real app's settings.
    public static func ephemeral(suiteName: String) -> SettingsStore {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        if defaults !== UserDefaults.standard { defaults.removePersistentDomain(forName: suiteName) }
        return SettingsStore(defaults: defaults)
    }

    /// Stored settings, or defaults when nothing (valid) is stored.
    public func loadSettings() -> AppSettings {
        load(AppSettings.self, key: Key.settings) ?? .default
    }

    public func saveSettings(_ settings: AppSettings) {
        save(settings, key: Key.settings)
    }

    /// Stored instances, or an empty list.
    public func loadInstances() -> [GitLabInstance] {
        load([GitLabInstance].self, key: Key.instances) ?? []
    }

    public func saveInstances(_ instances: [GitLabInstance]) {
        save(instances, key: Key.instances)
    }

    /// Collapsed popover sections.
    public func loadCollapsedSections() -> Set<AttentionSection> {
        let raw = load([String].self, key: Key.collapsedSections) ?? []
        return Set(raw.compactMap(AttentionSection.init(rawValue:)))
    }

    public func saveCollapsedSections(_ sections: Set<AttentionSection>) {
        save(sections.map(\.rawValue).sorted(), key: Key.collapsedSections)
    }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        let data = defaults.map { $0.data(forKey: key) } ?? memoryLock.withLock { memory[key] }
        guard let data else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? encoder.encode(value) else { return }
        if let defaults {
            defaults.set(data, forKey: key)
        } else {
            memoryLock.withLock { memory[key] = data }
        }
    }
}
