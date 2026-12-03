import Foundation
import GitLabCore
import Security

/// Keychain-backed `TokenStore`: generic password items, service = bundle identifier,
/// account = instance UUID, accessible after first unlock (works while the screen is locked).
///
/// The app is ad-hoc signed, so macOS may ask for Keychain access again after each update.
/// Each token is therefore read once per launch and cached in memory; a failed read (denied,
/// cancelled, missing) is cached too, so polling does not show a prompt every minute. A user
/// "Try Again" calls `resetFailures()`. A locked Keychain is not cached: it is a passing state
/// (`.keychainLocked`), retried with the next scheduled refresh. The actor keeps blocking Keychain
/// calls off the main actor.
actor KeychainTokenStore: TokenStore {
    /// Reads one item: `SecItemCopyMatching` in the app, a fake in tests.
    typealias CopyMatching = @Sendable (_ query: [String: Any]) -> (OSStatus, Data?)

    private let service: String
    private let copyMatching: CopyMatching
    private var cache: [UUID: String] = [:]
    private var failed: Set<UUID> = []

    init(service: String = AppIdentity.bundleIdentifier, copyMatching: @escaping CopyMatching = KeychainTokenStore.systemCopyMatching) {
        self.service = service
        self.copyMatching = copyMatching
    }

    static let systemCopyMatching: CopyMatching = { query in
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return (status, item as? Data)
    }

    func token(for instanceID: UUID) async throws(GitLabError) -> String {
        if let token = cache[instanceID] { return token }
        if failed.contains(instanceID) { throw .tokenUnavailable }
        var query = baseQuery(instanceID)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, data) = copyMatching(query)
        guard status == errSecSuccess, let data, let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            let error = Self.error(for: status == errSecSuccess ? errSecDecode : status)
            if error != .keychainLocked { failed.insert(instanceID) }
            Log.keychain.error("Token read failed: \(Self.describe(status), privacy: .public)")
            throw error
        }
        cache[instanceID] = token
        return token
    }

    func setToken(_ token: String, for instanceID: UUID) async throws(GitLabError) {
        let data = Data(token.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(baseQuery(instanceID) as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(instanceID)
            add.merge(update) { $1 }
            add[kSecAttrLabel as String] = "GitLab Menubar access token"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            Log.keychain.error("Token write failed: \(Self.describe(status), privacy: .public)")
            throw Self.error(for: status)
        }
        cache[instanceID] = token
        failed.remove(instanceID)
    }

    func deleteToken(for instanceID: UUID) async {
        cache[instanceID] = nil
        failed.remove(instanceID)
        let status = SecItemDelete(baseQuery(instanceID) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            Log.keychain.error("Token delete failed: \(Self.describe(status), privacy: .public)")
        }
    }

    func resetFailures() async {
        failed.removeAll()
    }

    private func baseQuery(_ instanceID: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: instanceID.uuidString,
            kSecUseDataProtectionKeychain as String: false,
        ]
    }

    /// A locked Keychain (no user interaction possible right now) is `.keychainLocked`; every other
    /// failure (missing item, denied or cancelled prompt, corrupt data) is "token unavailable".
    static func error(for status: OSStatus) -> GitLabError {
        switch status {
        case errSecInteractionNotAllowed, errSecNotAvailable: .keychainLocked
        default: .tokenUnavailable
        }
    }

    /// Short, non-sensitive description of a Keychain status for logs.
    static func describe(_ status: OSStatus) -> String {
        switch status {
        case errSecSuccess: "success"
        case errSecItemNotFound: "item not found"
        case errSecUserCanceled: "user cancelled"
        case errSecAuthFailed: "authorization failed"
        case errSecInteractionNotAllowed: "interaction not allowed"
        case errSecNoSuchKeychain: "no keychain"
        case errSecDuplicateItem: "duplicate item"
        case errSecDecode: "unreadable data"
        default: "OSStatus \(status)"
        }
    }
}
