import GitLabCore
import SwiftUI

/// Everything `--render-snapshots` renders, in light and dark:
/// - the popover in every `PreviewScenario` (at the real 680 pt cap) plus filter/search/selection states
///   and the full uncapped list,
/// - contact sheets: row variants, empty states, menu bar label states,
/// - each settings tab (and failing/permission variants),
/// - the add/edit instance sheet in idle / validating / success / error states.
enum SnapshotCatalog {
    static let popoverWidth: CGFloat = Metrics.popoverWidth
    static let sheetSize = CGSize(width: Metrics.sheetWidth, height: 560)

    static func snapshots(now: Date = .now) -> [Snapshot] {
        var result: [Snapshot] = []
        for scheme in [ColorScheme.light, .dark] {
            result += popovers(scheme, now: now)
            result += sheets(scheme, now: now)
            result += settings(scheme, now: now)
            result += editor(scheme, now: now)
        }
        return result
    }

    // MARK: Popover

    private static func popovers(_ scheme: ColorScheme, now: Date) -> [Snapshot] {
        var result: [Snapshot] = []
        let fit = CGSize(width: popoverWidth, height: 0)
        for scenario in PreviewScenario.allCases {
            let model = AppModel.preview(scenario, now: now)
            result.append(Snapshot("popover-\(scenario.rawValue)", colorScheme: scheme, size: fit) {
                PopoverView(model: model)
            })
        }
        let full = AppModel.preview(.populated, now: now)
        result.append(Snapshot("popover-populated-full", colorScheme: scheme, size: fit) {
            PopoverView(model: full, maxHeight: .infinity)
        })
        let selected = AppModel.preview(.populated, now: now)
        let selectedKey = selected.visibleItems.dropFirst(3).first?.id
        result.append(Snapshot("popover-keyboard-selection", colorScheme: scheme, size: fit) {
            PopoverView(model: selected, selection: selectedKey)
        })
        let review = AppModel.preview(.populated, now: now)
        review.roleFilter = .toReview
        result.append(Snapshot("popover-filter-to-review", colorScheme: scheme, size: fit) { PopoverView(model: review) })
        let mine = AppModel.preview(.populatedSingleInstance, now: now)
        mine.roleFilter = .mine
        mine.collapsedSections = [.waitingOnOthers]
        result.append(Snapshot("popover-filter-mine-collapsed", colorScheme: scheme, size: fit) { PopoverView(model: mine) })
        let search = AppModel.preview(.populated, now: now)
        search.searchText = "billing"
        result.append(Snapshot("popover-search", colorScheme: scheme, size: fit) { PopoverView(model: search) })
        let noResults = AppModel.preview(.populated, now: now)
        noResults.searchText = "kubernetes"
        result.append(Snapshot("popover-search-no-results", colorScheme: scheme, size: fit) { PopoverView(model: noResults) })
        let community = AppModel.preview(.populated, now: now)
        community.instanceFilter = Fixtures.secondaryInstanceID
        result.append(Snapshot("popover-instance-filter", colorScheme: scheme, size: fit) { PopoverView(model: community) })
        return result
    }

    // MARK: Contact sheets

    private static func sheets(_ scheme: ColorScheme, now: Date) -> [Snapshot] {
        let populated = AppModel.preview(.populated, now: now)
        let stale = AppModel.preview(.unreachableStale, now: now)
        return [
            Snapshot("sheet-rows", colorScheme: scheme, size: CGSize(width: popoverWidth, height: 0)) {
                RowContactSheet(items: populated.allItems, staleItem: stale.allItems.first)
            },
            Snapshot("sheet-empty-states", colorScheme: scheme, size: CGSize(width: popoverWidth * 2 + 1, height: 0)) {
                EmptyStateContactSheet()
            },
            Snapshot("sheet-menubar", colorScheme: scheme, size: CGSize(width: 520, height: 0)) {
                MenuBarContactSheet(now: now)
            },
        ]
    }

    // MARK: Settings

    private static func settings(_ scheme: ColorScheme, now: Date) -> [Snapshot] {
        var result: [Snapshot] = []
        let size = CGSize(width: Metrics.settingsWidth, height: 0)
        for tab in SettingsTab.allCases {
            let model = AppModel.preview(.populated, now: now)
            result.append(Snapshot("settings-\(tab.rawValue)", colorScheme: scheme, size: size) {
                SettingsTabContent(model: model, tab: tab, editor: .constant(nil))
            })
        }
        let variants: [(String, PreviewScenario, SettingsTab)] = [
            ("settings-instances-one-failing", .multipleInstancesOneFailing, .instances),
            ("settings-instances-token-invalid", .tokenInvalid, .instances),
            ("settings-instances-token-expiring", .tokenExpiringSoon, .instances),
            ("settings-instances-empty", .onboarding, .instances),
            ("settings-notifications-not-requested", .onboarding, .notifications),
            ("settings-notifications-denied", .notificationsDenied, .notifications),
            ("settings-notifications-requesting", .notificationsRequesting, .notifications),
            ("settings-notifications-refused", .notificationsRefused, .notifications),
            ("settings-notifications-refused-outside-applications", .notificationsRefusedOutsideApplications, .notifications),
        ]
        for (name, scenario, tab) in variants {
            let model = AppModel.preview(scenario, now: now)
            result.append(Snapshot(name, colorScheme: scheme, size: size) {
                SettingsTabContent(model: model, tab: tab, editor: .constant(nil))
            })
        }
        return result
    }

    // MARK: Instance editor

    private static func editor(_ scheme: ColorScheme, now: Date) -> [Snapshot] {
        let base = Fixtures.primaryBaseURL.absoluteString
        let validation = Fixtures.tokenValidation(for: Fixtures.primaryBaseURL, now: now)
        var noScope = validation
        noScope.scopes = ["read_user"]
        var expiring = validation
        expiring.expiresAt = now.addingTimeInterval(2 * 86_400)
        let stored = AppModel.preview(.populated, now: now).summary(for: Fixtures.primaryInstanceID, now: now)
        let states: [(String, InstanceEditorModel)] = [
            ("editor-add-idle", .init(previewMode: .add, name: "", baseURL: "", token: "", phase: .idle(InstanceEditorModel.addHint))),
            ("editor-add-invalid-url", .init(previewMode: .add, name: "", baseURL: "gitlab example", token: "",
                                             phase: .idle(InstanceEditorModel.addHint))),
            ("editor-add-insecure-url", .init(previewMode: .add, name: "", baseURL: "http://gitlab.example.com", token: "",
                                              phase: .idle(InstanceEditorModel.addHint))),
            ("editor-add-ready-to-check", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token",
                                                phase: .idle(InstanceEditorModel.checkHint))),
            ("editor-add-validating", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token",
                                            phase: .validating(host: "gitlab.example.com"))),
            ("editor-add-success", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token", phase: .valid(validation))),
            ("editor-add-success-expiring", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token", phase: .valid(expiring))),
            ("editor-add-missing-scope", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token", phase: .valid(noScope))),
            ("editor-add-error-token", .init(previewMode: .add, name: "Acme", baseURL: base, token: "invalid", phase: .failed(.unauthorized))),
            ("editor-add-error-unreachable", .init(previewMode: .add, name: "Acme", baseURL: base, token: "glpat-example-token",
                                                   phase: .failed(.unreachable(detail: nil)))),
            ("editor-edit-stored", .init(previewMode: .edit(Fixtures.primaryInstance), name: "Acme", baseURL: base, token: "",
                                         phase: stored.map { .stored($0) } ?? .idle(""))),
        ]
        return states.map { name, editor in
            Snapshot(name, colorScheme: scheme, size: sheetSize) { InstanceEditorSheet(editor: editor) }
        }
    }
}
