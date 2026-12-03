import Foundation

/// The role filter above the sections.
public enum RoleFilter: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case all
    /// MRs where my review is requested.
    case toReview
    /// MRs I authored or am assigned to.
    case mine

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .toReview: "To review"
        case .mine: "Mine"
        }
    }

    /// Whether an MR with `roles` passes this filter.
    public func includes(_ roles: MergeRequestRoles) -> Bool {
        switch self {
        case .all: true
        case .toReview: roles.isReviewer
        case .mine: roles.isMine
        }
    }
}

/// Free-text search over title, project, branches, author, reference and labels.
/// Case- and diacritic-insensitive; every whitespace-separated term must match somewhere.
public enum MergeRequestSearch {
    /// Normalized search terms of `query` (empty for a blank query).
    public static func terms(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map { normalize(String($0)) }.filter { !$0.isEmpty }
    }

    /// True when `mr` matches `query` (always true for a blank query).
    public static func matches(_ mr: MergeRequest, query: String) -> Bool {
        let terms = terms(query)
        guard !terms.isEmpty else { return true }
        let haystack = normalize(searchableText(of: mr))
        return terms.allSatisfy { haystack.contains($0) }
    }

    static func searchableText(of mr: MergeRequest) -> String {
        var parts = [
            mr.title, mr.project.name, mr.project.fullPath, mr.project.nameWithNamespace,
            mr.sourceBranch, mr.targetBranch,
            mr.author.name, mr.author.username, mr.author.handle,
            mr.reference, "!\(mr.iid)", mr.fullReference,
        ]
        parts += mr.labels.map(\.title)
        return parts.joined(separator: "\n")
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
