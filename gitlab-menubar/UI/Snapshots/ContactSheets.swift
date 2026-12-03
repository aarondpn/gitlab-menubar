import GitLabCore
import SwiftUI

/// Every row of the populated fixtures, plus hover / keyboard-selected / stale variants.
struct RowContactSheet: View {
    let items: [MergeRequestItem]
    let staleItem: MergeRequestItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            caption("All fixture rows")
            ForEach(items) { item in
                MergeRequestRow(item: item, isSelected: false, actions: .inert)
            }
            if let first = items.first {
                caption("Hovered")
                MergeRequestRow(item: first, isSelected: false, actions: .inert, isHovered: true)
                caption("Keyboard selected")
                MergeRequestRow(item: first, isSelected: true, actions: .inert)
            }
            if let staleItem {
                caption("Stale (instance unreachable)")
                MergeRequestRow(item: staleItem, isSelected: false, actions: .inert)
            }
        }
        .padding(.horizontal, Metrics.listInset)
        .padding(.bottom, Space.m)
        .popoverSurface()
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased())
            .font(Typo.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, Metrics.rowPaddingH)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xs)
    }
}

/// All popover body states side by side.
struct EmptyStateContactSheet: View {
    private let states: [(String, PopoverContent)] = [
        ("All clear", .allClear),
        ("No results", .noResults(query: "kubernetes")),
        ("Empty filter: To review", .emptyFilter(.toReview)),
        ("Empty filter: Mine", .emptyFilter(.mine)),
        ("Failed: unreachable", .failed(.unreachable(detail: nil))),
        ("Failed: token rejected", .failed(.unauthorized)),
        ("Failed: server error", .failed(.server(status: 502))),
        ("All instances paused", .noEnabledInstances),
    ]

    var body: some View {
        let columns = [GridItem(.fixed(Metrics.popoverWidth), spacing: 1), GridItem(.fixed(Metrics.popoverWidth), spacing: 1)]
        LazyVGrid(columns: columns, spacing: 1) {
            ForEach(states.indices, id: \.self) { index in
                VStack(spacing: 0) {
                    Text(states[index].0.uppercased())
                        .font(Typo.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding([.horizontal, .top], Space.l)
                    PopoverEmptyState(content: states[index].1, scopeName: "Acme", perform: { _ in }, clearSearch: {},
                                      showAll: {}, openSettings: {})
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .popoverSurface()
            }
            VStack(spacing: 0) {
                Text("LOADING").font(Typo.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], Space.l)
                LoadingSkeleton()
            }
            .popoverSurface()
        }
        .background(Color.primary.opacity(0.15))
    }
}

/// The status item in every badge state, on light and dark bars.
struct MenuBarContactSheet: View {
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(rows, id: \.0) { title, badge in
                HStack(spacing: Space.l) {
                    Text(title)
                        .font(Typo.meta)
                        .foregroundStyle(.secondary)
                        .frame(width: 190, alignment: .leading)
                    MenuBarPreview(badge: badge, dark: false)
                    MenuBarPreview(badge: badge, dark: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(Space.xl)
    }

    private var rows: [(String, MenuBarBadge)] {
        var rows: [(String, MenuBarBadge)] = []
        let scenarios: [(String, PreviewScenario)] = [
            ("Attention (populated)", .populated), ("Normal (all clear)", .allClear), ("Offline (unreachable)", .unreachableNoData),
            ("Offline with stale count", .unreachableStale), ("Needs token", .tokenInvalid), ("Setup (onboarding)", .onboarding),
        ]
        for (title, scenario) in scenarios {
            rows.append((title, AppModel.preview(scenario, now: now).badge))
        }
        let reviews = AppModel.preview(.populated, now: now)
        reviews.settings.badgeMode = .reviewRequestsOnly
        rows.append(("Review requests only", reviews.badge))
        let hidden = AppModel.preview(.populated, now: now)
        hidden.settings.badgeMode = .hidden
        rows.append(("Count hidden", hidden.badge))
        rows.append(("Large count", MenuBarBadge(style: .attention, count: 128, accessibilityLabel: "", help: "")))
        return rows
    }
}
