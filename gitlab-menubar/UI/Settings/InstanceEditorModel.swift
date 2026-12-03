import Foundation
import GitLabCore
import Observation

/// State of the add/edit instance sheet, including connection checks.
///
/// The token is only ever sent after an explicit action for the address as it stands: "Check
/// Connection", Return in a field, or the primary button. Editing the address never sends
/// anything (a half-typed host could belong to someone else). Once an address was confirmed by
/// such an action (or, when editing, it is the saved one), changing only the token re-checks it
/// automatically after a short pause.
///
/// The token lives only here, only as long as the sheet is open, and is cleared on save,
/// cancel and deinit of the sheet. It is never logged or persisted by the UI.
@Observable
final class InstanceEditorModel {
    enum Mode: Equatable {
        case add
        case edit(GitLabInstance)
    }

    enum Phase: Equatable {
        /// Nothing checked for the current inputs; the message says what's missing or what's next.
        case idle(String)
        /// Edit mode, no new token: what we know about the stored connection.
        case stored(InstanceSummary)
        case validating(host: String)
        case valid(TokenValidation)
        case failed(GitLabError)
    }

    /// The inputs a check ran for.
    private struct Inputs: Equatable {
        var url: URL
        var token: String
    }

    let mode: Mode
    var name: String { didSet { if name != oldValue { saveError = nil } } }
    var baseURLText: String { didSet { if baseURLText != oldValue { inputsChanged(.address) } } }
    var token: String = "" { didSet { if token != oldValue { inputsChanged(.token) } } }
    private(set) var phase: Phase
    private(set) var isSaving = false
    private(set) var saveError: GitLabError?
    let focusesToken: Bool

    @ObservationIgnored private let appModel: AppModel?
    @ObservationIgnored private let autoValidates: Bool
    /// Decides when the token may be sent (see `ConnectionCheckGate`).
    @ObservationIgnored private var gate = ConnectionCheckGate()
    /// The running or finished check and the inputs it is for.
    @ObservationIgnored private var check: (inputs: Inputs, task: Task<Result<TokenValidation, GitLabError>, Never>)?
    @ObservationIgnored private var debounce: Task<Void, Never>?

    init(appModel: AppModel, target: InstanceEditorTarget) {
        self.appModel = appModel
        autoValidates = true
        switch target {
        case .edit(let id, let focusToken):
            if let instance = appModel.instances.first(where: { $0.id == id }) {
                mode = .edit(instance)
                name = instance.name
                baseURLText = instance.baseURL.absoluteString
                focusesToken = focusToken
                gate = ConnectionCheckGate(confirmedURL: instance.baseURL)
                phase = .idle("")
                phase = idlePhase()
                return
            }
            fallthrough
        case .add:
            mode = .add
            name = ""
            baseURLText = ""
            focusesToken = false
            phase = .idle(Self.addHint)
        }
    }

    /// A fixed state for previews and snapshots (no checks run).
    init(previewMode mode: Mode, name: String, baseURL: String, token: String, phase: Phase, saveError: GitLabError? = nil) {
        appModel = nil
        autoValidates = false
        self.mode = mode
        self.name = name
        baseURLText = baseURL
        self.token = token
        self.phase = phase
        self.saveError = saveError
        focusesToken = false
    }

    static let addHint = "Enter your GitLab address and paste a token, then check the connection."
    static let checkHint = "Nothing is sent until you check the connection."

    var isEditing: Bool { mode != .add }

    var title: String {
        switch mode {
        case .add: "Add GitLab Instance"
        case .edit(let instance): "Edit \(instance.name)"
        }
    }

    private var urlResult: Result<URL, GitLabError> {
        Result { () throws(GitLabError) -> URL in try GitLabInstance.validatedBaseURL(from: baseURLText) }
    }

    var normalizedURL: URL? { try? urlResult.get() }

    /// Inline message under the URL field (plain http gets its own, friendly explanation).
    var urlProblem: String? {
        guard !baseURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, case .failure(let error) = urlResult else { return nil }
        return error.explanation
    }

    /// An instance for the address being edited (resolving avatar URLs of a validation result).
    var previewInstance: GitLabInstance? {
        normalizedURL.map { GitLabInstance(name: name, baseURL: $0) }
    }

    /// GitLab's "new token" page for the address, checked by `LinkPolicy`.
    var createTokenURL: URL? { normalizedURL.flatMap(LinkPolicy.createTokenURL(for:)) }

    private var trimmedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var currentInputs: Inputs? {
        guard let url = normalizedURL, !trimmedToken.isEmpty else { return nil }
        return Inputs(url: url, token: trimmedToken)
    }

    /// "Check Connection" is possible: an address and a token, and no check running for exactly these.
    var canCheck: Bool {
        guard let inputs = currentInputs, !isSaving else { return false }
        if case .validating = phase, check?.inputs == inputs { return false }
        return true
    }

    var canSave: Bool {
        guard !isSaving, normalizedURL != nil else { return false }
        if case .valid(let validation) = phase, !validation.hasRequiredScope { return false }
        return isEditing || !trimmedToken.isEmpty
    }

    var saveTitle: String { isEditing ? "Save" : "Add Instance" }

    // MARK: Checking

    private func inputsChanged(_ edit: ConnectionCheckGate.Edit) {
        saveError = nil
        debounce?.cancel()
        debounce = nil
        guard autoValidates else { return }
        if let check, check.inputs != currentInputs {
            check.task.cancel()
            self.check = nil
        }
        phase = idlePhase()
        // Only a token change for an address the user already confirmed checks by itself.
        guard gate.allowsAutomaticCheck(after: edit, url: normalizedURL, token: token), let inputs = currentInputs else { return }
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, self.currentInputs == inputs else { return }
            _ = await self.validate(inputs)
        }
    }

    /// Explicit "Check Connection" (button or Return in a field): confirms the address and checks.
    func checkConnection() {
        guard autoValidates, let inputs = currentInputs else { return }
        gate.confirm(inputs.url)
        debounce?.cancel()
        Task { _ = await validate(inputs) }
    }

    /// Runs (or joins) the check for `inputs` and publishes the result while the inputs still match.
    private func validate(_ inputs: Inputs) async -> Result<TokenValidation, GitLabError> {
        let task: Task<Result<TokenValidation, GitLabError>, Never>
        if let check, check.inputs == inputs {
            task = check.task
        } else {
            check?.task.cancel()
            guard let appModel else { return .failure(.cancelled) }
            task = Task {
                do throws(GitLabError) {
                    return .success(try await appModel.validate(baseURL: inputs.url, token: inputs.token))
                } catch {
                    return .failure(error)
                }
            }
            check = (inputs, task)
            phase = .validating(host: inputs.url.host() ?? inputs.url.absoluteString)
        }
        let result = await task.value
        guard currentInputs == inputs, check?.inputs == inputs else { return result }
        switch result {
        case .success(let validation): phase = .valid(validation)
        case .failure(.cancelled): break
        case .failure(let error): phase = .failed(error)
        }
        return result
    }

    private func idlePhase() -> Phase {
        if case .edit(let instance) = mode, trimmedToken.isEmpty {
            if let url = normalizedURL, url != instance.baseURL {
                return .idle("The saved token is checked against the new address when you save.")
            }
            if let summary = appModel?.summary(for: instance.id) { return .stored(summary) }
            return .idle("The saved token is kept. Paste a new token to replace it.")
        }
        if normalizedURL == nil { return .idle(Self.addHint) }
        if trimmedToken.isEmpty { return .idle("Paste a personal access token with the read_api scope.") }
        return .idle(Self.checkHint)
    }

    // MARK: Save

    /// The primary button (also an explicit confirmation): checks the inputs if they haven't been,
    /// then saves. Returns true when the sheet can close.
    func save() async -> Bool {
        guard canSave, let url = normalizedURL, let appModel else { return false }
        gate.confirm(url)
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newToken = trimmedToken.isEmpty ? nil : trimmedToken
        if let newToken {
            // Show who the token belongs to (and stop on a missing scope) before saving.
            switch await validate(Inputs(url: url, token: newToken)) {
            case .success(let validation) where validation.hasRequiredScope: break
            case .success: return false
            case .failure: return false
            }
        }
        do {
            switch mode {
            case .add:
                guard let newToken else { return false }
                try await appModel.addInstance(name: trimmedName.isEmpty ? (url.host() ?? "GitLab") : trimmedName,
                                               baseURL: url, token: newToken)
            case .edit(let original):
                var updated = original
                updated.name = trimmedName.isEmpty ? original.name : trimmedName
                updated.baseURL = url
                if updated != original || newToken != nil {
                    try await appModel.updateInstance(updated, token: newToken)
                }
            }
            discardSecrets()
            return true
        } catch {
            saveError = error
            return false
        }
    }

    /// Forgets the token and stops checks (sheet closing).
    func discardSecrets() {
        debounce?.cancel()
        debounce = nil
        check?.task.cancel()
        check = nil
        if !token.isEmpty { token = "" }
    }
}
