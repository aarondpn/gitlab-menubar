import Foundation

/// Remembers which optional GraphQL fields one instance does not support, so the fallback
/// (drop + retry) happens once per instance and launch, not on every request.
actor FieldSupport {
    private(set) var unsupported: Set<OptionalField> = []

    init(unsupported: Set<OptionalField> = []) {
        self.unsupported = unsupported
    }

    func markUnsupported(_ fields: Set<OptionalField>) {
        let added = fields.subtracting(unsupported)
        guard !added.isEmpty else { return }
        unsupported.formUnion(added)
        Log.client.info("Server lacks optional fields: \(added.map(\.rawValue).sorted().joined(separator: ", "), privacy: .public)")
    }
}
