import GitLabCore
import SwiftUI

/// One merge request. Title is the hero; the reason chip says why it's here; metadata is
/// quiet; the status cluster is right-aligned so states scan as columns.
struct MergeRequestRow: View {
    let item: MergeRequestItem
    let isSelected: Bool
    let actions: MergeRequestActions

    @State private var isHovered: Bool
    @Environment(\.referenceDate) private var now

    init(item: MergeRequestItem, isSelected: Bool, actions: MergeRequestActions, isHovered: Bool = false) {
        self.item = item
        self.isSelected = isSelected
        self.actions = actions
        _isHovered = State(initialValue: isHovered)
    }

    var body: some View {
        let mr = item.mergeRequest
        HStack(alignment: .top, spacing: Metrics.rowColumnGap) {
            AvatarView(user: mr.author, url: item.authorAvatarURL)
                .help("Author: " + mr.author.displayName)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    title
                    Spacer(minLength: Space.xs)
                    trailingSlot
                }
                metadataLine
            }
        }
        .padding(.horizontal, Metrics.rowPaddingH)
        .padding(.vertical, Metrics.rowPaddingV)
        .background(RowHighlight(isSelected: isSelected, isHovered: isHovered))
        .contentShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .onTapGesture { actions.open(item) }
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .contextMenu { MergeRequestContextMenu(item: item, actions: actions) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { actions.open(item) }
        .accessibilityAction(named: "Copy link") { actions.copyLink(item) }
        .accessibilityAction(named: "Open pipeline") { actions.openPipeline(item) }
    }

    /// Reason chip, project and reference, then the status cluster.
    private var metadataLine: some View {
        HStack(spacing: Space.s) {
            if item.primaryReason != .draft {
                ReasonChip(reason: item.primaryReason, otherReasons: item.attention.secondaryReasons)
            }
            Text(projectReference)
                .font(Typo.meta)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(projectReferenceHelp)
                .layoutPriority(-1)
            Spacer(minLength: Space.xs)
            StatusCluster(item: item, onOpenPipeline: { actions.openPipeline(item) })
                .opacity(item.isStale ? 0.55 : 1)
        }
    }

    private var projectReference: String {
        let mr = item.mergeRequest
        return "\(mr.project.name) \(mr.reference)"
    }

    private var projectReferenceHelp: String {
        let mr = item.mergeRequest
        return "\(mr.project.nameWithNamespace) \(mr.reference) · \(mr.sourceBranch) → \(mr.targetBranch)"
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs + 1) {
            if item.mergeRequest.draft { DraftBadge() }
            Text(displayTitle)
                .font(Typo.rowTitle)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(item.mergeRequest.title)
        }
    }

    /// Relative time; on hover/selection a copy-link button takes its place.
    private var trailingSlot: some View {
        let updated = item.mergeRequest.updatedAt
        let showsAction = isHovered || isSelected
        return Text(RelativeTime.compact(updated, now: now))
            .font(Typo.metaDigits)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .opacity(showsAction ? 0 : 1)
            .frame(minWidth: Metrics.timeColumn, alignment: .trailing)
            .help("Updated " + RelativeTime.absolute(updated))
            .overlay(alignment: .trailing) {
                if showsAction {
                    Button { actions.copyLink(item) } label: {
                        Image(systemName: "link").font(Typo.meta.weight(.semibold))
                    }
                    .buttonStyle(IconButtonStyle(diameter: 20))
                    .help("Copy link (⌘C)")
                    .accessibilityLabel("Copy link")
                }
            }
    }

    /// The title without a "Draft:" style prefix when the draft badge already says it.
    private var displayTitle: String {
        let title = item.mergeRequest.title
        guard item.mergeRequest.draft else { return title }
        for prefix in ["Draft:", "[Draft]", "(Draft)", "WIP:", "[WIP]"] where title.lowercased().hasPrefix(prefix.lowercased()) {
            let stripped = title.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return stripped.isEmpty ? title : stripped
        }
        return title
    }

    private var accessibilityLabel: String {
        let mr = item.mergeRequest
        var parts = [mr.title]
        if mr.draft { parts.append("draft") }
        parts.append(item.primaryReason.title)
        parts.append("\(mr.project.name) \(mr.reference), by \(mr.author.displayName)")
        parts.append("updated " + RelativeTime.spoken(mr.updatedAt, now: now))
        return parts.joined(separator: ", ")
    }

    private var accessibilityValue: String {
        let mr = item.mergeRequest
        var parts: [String] = []
        if let pipeline = mr.pipeline { parts.append("Pipeline " + pipeline.displayLabel.lowercased()) }
        if !item.approvals.isEmpty { parts.append(item.approvals.description) }
        if mr.unresolvedThreads > 0 { parts.append("\(mr.unresolvedThreads) unresolved threads") }
        if mr.hasConflicts { parts.append("merge conflicts") } else if mr.needsRebase { parts.append("needs rebase") }
        let more = item.attention.secondaryReasons.map(\.title)
        if !more.isEmpty { parts.append("also: " + more.joined(separator: ", ")) }
        if item.isStale { parts.append("last known data") }
        return parts.joined(separator: ", ")
    }
}

/// Small outlined "Draft" marker in front of the title.
struct DraftBadge: View {
    var body: some View {
        Text("Draft")
            .font(Typo.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.tertiary, lineWidth: 1))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Hover/selection background of a row. Selection is the keyboard focus indicator, so it is
/// clearly stronger than hover and gets an accent edge.
struct RowHighlight: View {
    let isSelected: Bool
    let isHovered: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        if isSelected {
            shape.fill(Color.accentColor.opacity(contrast == .increased ? 0.26 : 0.16))
                .overlay(shape.strokeBorder(Color.accentColor.opacity(contrast == .increased ? 0.9 : 0.45), lineWidth: 1))
        } else if isHovered {
            shape.fill(Color.primary.opacity(contrast == .increased ? 0.1 : 0.06))
        } else {
            shape.fill(Color.clear)
        }
    }
}
