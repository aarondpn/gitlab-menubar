import Foundation
import GitLabCore

/// Instance management: validation, add, edit (base URL and token together), removal.
extension LiveBackend {
    public func validate(baseURL: URL, token: String) async throws(GitLabError) -> TokenValidation {
        // https only: plain http is rejected here, before any request (and before ATS would).
        let normalized = try GitLabInstance.validatedBaseURL(from: baseURL.absoluteString)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw .unauthorized }
        let client = GitLabClient(baseURL: normalized, token: token, transport: dependencies.transport)
        return try await client.validate()
    }

    public func addInstance(name: String, baseURL: URL, token: String) async throws(GitLabError) -> GitLabInstance {
        let normalized = try GitLabInstance.validatedBaseURL(from: baseURL.absoluteString)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let validation = try await validate(baseURL: normalized, token: token)
        guard validation.hasRequiredScope else { throw .insufficientScope }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let instance = GitLabInstance(name: trimmedName.isEmpty ? (normalized.host() ?? "GitLab") : trimmedName,
                                      baseURL: normalized, isEnabled: true, user: validation.user)
        try await dependencies.tokenStore.setToken(token, for: instance.id)

        instances.append(instance)
        persistInstances()
        let expiry = validation.expiryInfo(checkedAt: now)
        records[instance.id] = CachedInstanceRecord(tokenExpiry: expiry)
        model?.setTokenExpiry(expiry, for: instance.id)
        await saveRecord(instance.id)
        Log.backend.info("Added an instance")
        scheduler.setInstances(enabledIDs)
        return instance
    }

    public func updateInstance(_ instance: GitLabInstance, token: String?) async throws(GitLabError) {
        guard let existing = self.instance(instance.id) else { return }
        let id = instance.id
        var updated = instance
        updated.baseURL = try GitLabInstance.validatedBaseURL(from: instance.baseURL.absoluteString)
        let trimmedName = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.name = trimmedName.isEmpty ? existing.name : trimmedName
        let newToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let newToken, newToken.isEmpty { throw .unauthorized }

        // Validate the FINAL pair before touching anything: the new (or current) base URL with
        // the new (or stored) token.
        let baseURLChanged = updated.baseURL != existing.baseURL
        var validation: TokenValidation?
        if baseURLChanged || newToken != nil {
            let tokenToCheck: String
            if let newToken { tokenToCheck = newToken } else { tokenToCheck = try await dependencies.tokenStore.token(for: id) }
            let result = try await validate(baseURL: updated.baseURL, token: tokenToCheck)
            guard result.hasRequiredScope else { throw .insufficientScope }
            validation = result
            updated.user = result.user
        }

        // The instance may have been removed while validating.
        guard self.instance(id) != nil else { return }
        if let newToken { try await dependencies.tokenStore.setToken(newToken, for: id) }
        guard let index = instances.firstIndex(where: { $0.id == id }) else {
            // Removed while the token was being saved: don't leave it behind in the Keychain.
            if newToken != nil { await dependencies.tokenStore.deleteToken(for: id) }
            return
        }
        instances[index] = updated
        persistInstances()

        // Re-enabled after a pause: start from a fresh baseline instead of diffing everything that
        // happened meanwhile (no burst of old changes, no merged/closed lookups for the pause).
        let reEnabled = !existing.isEnabled && updated.isEnabled
        if reEnabled, validation == nil || !baseURLChanged, var record = records[id] {
            record.clearData()
            records[id] = record
            await saveRecord(id)
        }

        if let validation {
            // Results of refreshes started with the old URL or token are discarded.
            generations[id, default: 0] += 1
            let expiry = validation.expiryInfo(checkedAt: now)
            if baseURLChanged {
                // Another server: start over (fresh baseline, no notifications for its data).
                fieldSupport[id] = nil
                records[id] = CachedInstanceRecord(tokenExpiry: expiry)
                model?.resetInstanceData(id)
            } else {
                var record = records[id] ?? CachedInstanceRecord()
                record.tokenExpiry = expiry
                record.expiryReminderSentAt = nil
                records[id] = record
            }
            model?.setTokenExpiry(expiry, for: id)
            await saveRecord(id)
            Log.backend.info("Updated an instance (base URL changed: \(baseURLChanged), new token: \(newToken != nil))")
        }
        scheduler.setInstances(enabledIDs)
        if validation != nil, updated.isEnabled { scheduler.tokenChanged(id) }
    }

    public func removeInstance(id: UUID) async {
        generations[id, default: 0] += 1
        instances.removeAll { $0.id == id }
        persistInstances()
        scheduler.setInstances(enabledIDs)
        records[id] = nil
        fieldSupport[id] = nil
        await dependencies.tokenStore.deleteToken(for: id)
        await dependencies.snapshotCache.remove(instanceID: id)
        Log.backend.info("Removed an instance")
    }
}
