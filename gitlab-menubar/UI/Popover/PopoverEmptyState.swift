import GitLabCore
import SwiftUI

/// Every non-list body state of the popover (except loading and onboarding).
struct PopoverEmptyState: View {
    let content: PopoverContent
    var scopeName: String?
    let perform: (RecoveryAction) -> Void
    let clearSearch: () -> Void
    let showAll: () -> Void
    let openSettings: () -> Void

    var body: some View {
        switch content {
        case .allClear:
            EmptyStateView(symbol: "checkmark.circle.fill", tone: .success, title: "All clear",
                           message: "No open merge requests" + (scopeName.map { " on \($0)" } ?? "") + ". Enjoy the quiet.",
                           celebrates: true)
        case .noResults(let query):
            EmptyStateView(symbol: "magnifyingglass", tone: .neutral, title: "No matches",
                           message: "Nothing matches “\(query)”. Search looks at titles, projects, branches, authors and references.") {
                Button("Clear Search", action: clearSearch)
            }
        case .emptyFilter(let filter):
            emptyFilter(filter)
        case .failed(let error):
            EmptyStateView(symbol: error.symbolName, tone: error.tone, title: error.title, message: error.explanation) {
                VStack(spacing: Space.s) {
                    if error.recovery != .none {
                        Button(error.recovery.title) { perform(error.recovery) }
                            .buttonStyle(.borderedProminent)
                    }
                    if error.isConnectivityProblem {
                        Text("Retrying automatically.")
                            .font(Typo.meta)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        case .noEnabledInstances:
            EmptyStateView(symbol: "pause.circle", tone: .neutral, title: "All instances are paused",
                           message: "Turn an instance back on in Settings to see its merge requests.") {
                Button("Open Settings…", action: openSettings)
            }
        case .list, .loading, .onboarding:
            EmptyView()
        }
    }

    @ViewBuilder
    private func emptyFilter(_ filter: RoleFilter) -> some View {
        switch filter {
        case .toReview:
            EmptyStateView(symbol: "eye", tone: .neutral, title: "No review requests",
                           message: "Nobody is waiting for your review right now.") {
                Button("Show All", action: showAll)
            }
        case .mine:
            EmptyStateView(symbol: "person.crop.circle", tone: .neutral, title: "Nothing of yours is open",
                           message: "You have no open merge requests as author or assignee.") {
                Button("Show All", action: showAll)
            }
        case .all:
            EmptyStateView(symbol: "tray", tone: .neutral, title: "Nothing here", message: "No merge requests match the current filters.") {
                Button("Show All", action: showAll)
            }
        }
    }
}
