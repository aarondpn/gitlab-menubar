import Foundation
import Observation

/// A short confirmation ("Copied link to !482") that clears itself.
@Observable
final class TransientMessage {
    private(set) var text: String?
    @ObservationIgnored private var clearTask: Task<Void, Never>?

    func show(_ text: String, for duration: Duration = .seconds(1.8)) {
        self.text = text
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.text = nil
        }
    }
}
