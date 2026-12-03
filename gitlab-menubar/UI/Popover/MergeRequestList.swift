import GitLabCore
import SwiftUI

/// The sectioned, lazily rendered list. Its height follows the content up to `maxHeight`,
/// then it scrolls; the keyboard selection is kept visible.
struct MergeRequestList: View {
    let sections: [MergeRequestSection]
    let showsCaughtUp: Bool
    let selection: MergeRequestKey?
    let maxHeight: CGFloat
    let actions: MergeRequestActions
    let onToggle: (AttentionSection) -> Void

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if showsCaughtUp {
                        AllCaughtUpCard(waitingCount: sections.filter { $0.section == .waitingOnOthers }.reduce(0) { $0 + $1.count })
                    }
                    ForEach(sections) { section in
                        SectionHeader(section: section) { onToggle(section.section) }
                        if !section.isCollapsed {
                            ForEach(section.items) { item in
                                MergeRequestRow(item: item, isSelected: item.id == selection, actions: actions)
                                    .id(item.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.listInset)
                .padding(.bottom, Space.m)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: max(1, min(contentHeight, maxHeight)))
            .onChange(of: selection) { _, key in
                guard let key else { return }
                proxy.scrollTo(key)
            }
        }
    }
}
