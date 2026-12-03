import AppKit
import GitLabCore
import SwiftUI

/// The menu bar popover: header, filters, notices, the list (or a state view), footer.
/// Talks only to `AppModel`.
struct PopoverView: View {
    @Bindable var model: AppModel
    var maxHeight: CGFloat

    @State private var selection: MergeRequestKey?
    @State private var windowHandle = PopoverWindowHandle()
    @State private var chromeHeight: CGFloat = 120
    @State private var footerHeight: CGFloat = 30
    @State private var feedback = TransientMessage()
    @FocusState private var isSearchFocused: Bool
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, maxHeight: CGFloat = Metrics.popoverMaxHeight, selection: MergeRequestKey? = nil) {
        self.model = model
        self.maxHeight = maxHeight
        _selection = State(initialValue: selection)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            layout(now: context.date)
                .environment(\.referenceDate, context.date)
        }
        .frame(width: Metrics.popoverWidth)
        .popoverSurface()
        .background {
            PopoverKeyMonitor(handle: windowHandle, onKey: handleKey, onOpen: popoverDidBecomeKey)
        }
        .onAppear { model.popoverDidOpen() }
    }

    // MARK: Layout

    @ViewBuilder
    private func layout(now: Date) -> some View {
        let content = model.content
        let notices = showsNotices(content) ? model.notices(now: now) : []
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                PopoverHeader(status: headerStatus(now: now), isRefreshing: model.isRefreshing,
                              canRefresh: !model.enabledInstances.isEmpty,
                              onRefresh: model.refreshNow, onSettings: showSettings)
                if showsFilters(content) {
                    FilterBar(model: model, isSearchFocused: $isSearchFocused)
                }
                if !notices.isEmpty {
                    NoticeStack(notices: notices, showsInstanceName: model.enabledInstances.count > 1) { action, id in
                        perform(action, instanceID: id)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chromeHeight = $0 }
            Divider()
            mainContent(for: content)
            Divider()
            PopoverFooter(instances: model.instanceSummaries(now: now).filter { $0.instance.isEnabled },
                          message: feedback.text, onQuit: { NSApp.terminate(nil) })
                .animation(reduceMotion ? nil : Motion.gentle, value: feedback.text)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
    }

    @ViewBuilder
    private func mainContent(for content: PopoverContent) -> some View {
        switch content {
        case .list:
            MergeRequestList(sections: model.sections, showsCaughtUp: model.isAttentionClear && !model.isSearching,
                             selection: selection, maxHeight: listMaxHeight, actions: rowActions, onToggle: toggle)
        case .loading:
            LoadingSkeleton()
        case .onboarding:
            OnboardingView { perform(.addInstance) }
        default:
            PopoverEmptyState(content: content, scopeName: scopeName, perform: { perform($0, instanceID: failingInstanceID(content)) },
                              clearSearch: model.clearSearch, showAll: { model.roleFilter = .all },
                              openSettings: showSettings)
        }
    }

    private var listMaxHeight: CGFloat {
        guard maxHeight.isFinite else { return .infinity }
        return max(200, maxHeight - chromeHeight - footerHeight - 2)
    }

    private func showsFilters(_ content: PopoverContent) -> Bool {
        switch content {
        case .list, .noResults, .emptyFilter: true
        case .allClear: model.showsInstanceFilter
        case .onboarding, .loading, .failed, .noEnabledInstances: false
        }
    }

    private func showsNotices(_ content: PopoverContent) -> Bool {
        switch content {
        case .onboarding, .failed: false
        default: true
        }
    }

    /// The instance behind a full-screen failure, so "Update Token" / "Edit Instance" open the right sheet.
    private func failingInstanceID(_ content: PopoverContent) -> UUID? {
        guard case .failed(let error) = content else { return nil }
        return model.enabledInstances.first { model.status(for: $0.id).error == error }?.id
    }

    private var scopeName: String? {
        if let id = model.effectiveInstanceFilter { return model.instances.first { $0.id == id }?.name }
        return model.enabledInstances.count == 1 ? model.enabledInstances.first?.name : nil
    }

    private func headerStatus(now: Date) -> HeaderStatus {
        if model.needsOnboarding { return HeaderStatus(text: "Not connected yet") }
        let enabled = model.enabledInstances
        if enabled.isEmpty { return HeaderStatus(text: "Paused") }
        if model.isRefreshing { return HeaderStatus(text: model.hasAnyData ? "Updating…" : "Loading…") }
        let errors = enabled.compactMap { model.status(for: $0.id).error }
        let allFailed = errors.count == enabled.count
        let updated = model.lastUpdatedAt.map { RelativeTime.phrase($0, now: now) }
        if allFailed {
            let offline = errors.allSatisfy(\.isConnectivityProblem)
            let auth = errors.contains(where: \.isAuthenticationProblem)
            let lead = offline ? "Offline" : auth ? "Token problem" : "Last update failed"
            return HeaderStatus(text: updated.map { lead + " · updated " + $0 } ?? lead, tone: .warning,
                                symbol: offline ? "wifi.exclamationmark" : auth ? "key.slash" : "exclamationmark.triangle.fill")
        }
        guard let updated else { return HeaderStatus(text: "") }
        return HeaderStatus(text: "Updated " + updated)
    }

    // MARK: Actions

    private var rowActions: MergeRequestActions {
        MergeRequestActions(
            open: { item in open(item.webURL) },
            openPipeline: { item in open(item.pipelineURL) },
            copyLink: { item in
                guard let url = item.webURL else { return }
                Pasteboard.copy(url.absoluteString)
                feedback.show("Copied link to " + item.mergeRequest.reference)
            },
            copyReference: { item in
                Pasteboard.copy(item.mergeRequest.fullReference)
                feedback.show("Copied " + item.mergeRequest.fullReference)
            },
            copySourceBranch: { item in
                Pasteboard.copy(item.mergeRequest.sourceBranch)
                feedback.show("Copied branch name")
            }
        )
    }

    /// Opens a link that passed `LinkPolicy` (nil = blocked or missing: nothing happens).
    private func open(_ url: URL?) {
        guard BrowserLink.open(url) else {
            if url == nil { feedback.show("This link can't be opened") }
            return
        }
        windowHandle.close()
    }

    private func showSettings() {
        SettingsWindowOpener.open(openSettings)
        windowHandle.close()
    }

    private func perform(_ action: RecoveryAction, instanceID: UUID? = nil) {
        switch model.perform(action, instanceID: instanceID) {
        case .handled:
            break
        case .openSettingsWindow:
            showSettings()
        case .openSystemNotificationSettings:
            BrowserLink.openNotificationSettings()
        }
    }

    private func toggle(_ section: AttentionSection) {
        withMotion(reduceMotion) { model.toggleCollapsed(section) }
    }

    private func popoverDidBecomeKey() {
        model.popoverDidOpen()
        selection = nil
        if model.content == .list || model.isSearching { isSearchFocused = true }
    }

    // MARK: Keyboard

    private var selectedItem: MergeRequestItem? {
        guard let selection else { return nil }
        return model.visibleItems.first { $0.id == selection }
    }

    private func handleKey(_ key: PopoverKey) -> Bool {
        switch key {
        case .down, .up:
            guard model.content == .list else { return false }
            selection = model.visibleItem(from: selectedItem?.id, offset: key == .down ? 1 : -1)?.id
            return true
        case .open:
            guard let item = selectedItem ?? (model.isSearching ? model.visibleItems.first : nil) else { return false }
            rowActions.open(item)
            return true
        case .copy:
            guard let item = selectedItem else { return false }
            rowActions.copyLink(item)
            return true
        case .refresh:
            model.refreshNow()
            return true
        case .find:
            guard showsFilters(model.content) else { return false }
            isSearchFocused = true
            return true
        case .settings:
            showSettings()
            return true
        case .escape:
            if !model.searchText.isEmpty {
                model.clearSearch()
                return true
            }
            windowHandle.close()
            return true
        }
    }
}

#Preview("Populated") {
    PopoverView(model: .preview(.populated))
}

#Preview("Unreachable, stale") {
    PopoverView(model: .preview(.unreachableStale))
}

#Preview("Onboarding") {
    PopoverView(model: .preview(.onboarding))
}
