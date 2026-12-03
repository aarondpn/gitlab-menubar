import GitLabCore

/// What a row can do. Built once by `PopoverView`; rows only call these closures.
struct MergeRequestActions {
    var open: (MergeRequestItem) -> Void
    var openPipeline: (MergeRequestItem) -> Void
    var copyLink: (MergeRequestItem) -> Void
    var copyReference: (MergeRequestItem) -> Void
    var copySourceBranch: (MergeRequestItem) -> Void

    /// Does nothing (previews, snapshots).
    static let inert = MergeRequestActions(open: { _ in }, openPipeline: { _ in }, copyLink: { _ in },
                                           copyReference: { _ in }, copySourceBranch: { _ in })
}
