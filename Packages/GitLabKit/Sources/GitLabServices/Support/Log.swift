import Foundation
import os

/// Loggers for the services module (subsystem = bundle identifier).
///
/// Rules: never log tokens or `Authorization` headers; host names only at debug level and
/// marked private; MR titles and user names are never logged.
enum Log {
    static let client = Logger(subsystem: AppIdentity.bundleIdentifier, category: "client")
    static let refresh = Logger(subsystem: AppIdentity.bundleIdentifier, category: "refresh")
    static let keychain = Logger(subsystem: AppIdentity.bundleIdentifier, category: "keychain")
    static let cache = Logger(subsystem: AppIdentity.bundleIdentifier, category: "cache")
    static let notifications = Logger(subsystem: AppIdentity.bundleIdentifier, category: "notifications")
    static let system = Logger(subsystem: AppIdentity.bundleIdentifier, category: "system")
    static let backend = Logger(subsystem: AppIdentity.bundleIdentifier, category: "backend")
}
