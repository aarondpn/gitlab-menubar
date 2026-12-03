import GitLabCore
import SwiftUI

/// Right-click menu of a row.
struct MergeRequestContextMenu: View {
    let item: MergeRequestItem
    let actions: MergeRequestActions

    var body: some View {
        Button("Open Merge Request") { actions.open(item) }
            .disabled(item.webURL == nil)
        Button("Open Pipeline") { actions.openPipeline(item) }
            .disabled(item.pipelineURL == nil)
        Divider()
        Button("Copy Link") { actions.copyLink(item) }
            .disabled(item.webURL == nil)
        Button("Copy Reference (\(item.mergeRequest.fullReference))") { actions.copyReference(item) }
        Button("Copy Source Branch") { actions.copySourceBranch(item) }
    }
}
