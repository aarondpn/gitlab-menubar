import GitLabCore
import SwiftUI

/// Compact, right-aligned state of a merge request: conflict/rebase, unresolved threads,
/// approvals, pipeline. The pipeline sits in a fixed slot at the far right, so pipeline states
/// line up in one column down the list.
struct StatusCluster: View {
    let item: MergeRequestItem
    let onOpenPipeline: () -> Void

    var body: some View {
        let mr = item.mergeRequest
        HStack(spacing: Space.m) {
            if mr.hasConflicts {
                StatusGlyph(symbol: "exclamationmark.triangle.fill", tone: .critical, help: "Merge conflicts")
            } else if mr.needsRebase {
                StatusGlyph(symbol: "arrow.triangle.branch", tone: .warning, help: "Needs rebase")
            }
            if mr.unresolvedThreads > 0 {
                StatusGlyph(symbol: "bubble.left.and.bubble.right", text: "\(mr.unresolvedThreads)",
                            tone: mr.roles.isMine ? .warning : .neutral,
                            help: mr.unresolvedThreads == 1 ? "1 unresolved thread" : "\(mr.unresolvedThreads) unresolved threads")
            }
            if !item.approvals.isEmpty {
                let approvals = item.approvals
                StatusGlyph(symbol: approvals.isSatisfied ? "checkmark.seal.fill" : "checkmark.seal",
                            text: approvals.compactText, tone: approvals.isSatisfied ? .success : .neutral,
                            help: approvals.description)
            }
            PipelineGlyph(pipeline: mr.pipeline, canOpen: item.pipelineURL != nil, onOpen: onOpenPipeline)
        }
    }
}

/// Pipeline status in a fixed-width slot; clickable when the pipeline page is known.
struct PipelineGlyph: View {
    let pipeline: Pipeline?
    let canOpen: Bool
    let onOpen: () -> Void
    @State private var isHovered = false

    var body: some View {
        if let pipeline {
            let family = pipeline.status.family
            let help = "Pipeline: " + pipeline.displayLabel + (canOpen ? " — click to open" : "")
            Button(action: onOpen) {
                Image(systemName: family.symbolName)
                    .font(Typo.statusGlyph.weight(.medium))
                    .foregroundStyle(family.tone.foreground)
                    .frame(width: Metrics.pipelineSlot, height: Metrics.pipelineSlot)
                    .background(Circle().fill(Color.primary.opacity(isHovered && canOpen ? 0.1 : 0)).padding(-3))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canOpen)
            .onHover { isHovered = $0 }
            .pointerStyle(canOpen ? .link : nil)
            .help(help)
            .accessibilityLabel("Pipeline " + pipeline.displayLabel.lowercased())
        } else {
            Color.clear
                .frame(width: Metrics.pipelineSlot, height: Metrics.pipelineSlot)
                .accessibilityHidden(true)
        }
    }
}
