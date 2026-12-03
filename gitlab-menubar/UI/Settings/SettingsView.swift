import GitLabCore
import SwiftUI

/// Which instance sheet is open.
enum InstanceEditorTarget: Identifiable, Hashable {
    case add
    case edit(UUID, focusToken: Bool)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let id, let focusToken): "edit-\(id.uuidString)-\(focusToken)"
        }
    }
}

/// The Settings window: four tabs. Honors `AppModel.settingsRequest` (from banners and onboarding).
struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var tab: SettingsTab
    @State private var editor: InstanceEditorTarget?

    init(model: AppModel, initialTab: SettingsTab = .instances) {
        self.model = model
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $tab) {
            ForEach(SettingsTab.allCases) { tab in
                SettingsTabContent(model: model, tab: tab, editor: $editor)
                    .tabItem { Label(tab.title, systemImage: tab.symbolName) }
                    .tag(tab)
            }
        }
        .sheet(item: $editor) { target in
            InstanceEditorSheet(appModel: model, target: target)
        }
        .onAppear(perform: consumeRequest)
        .onChange(of: model.settingsRequest) { consumeRequest() }
    }

    private func consumeRequest() {
        guard let request = model.consumeSettingsRequest() else { return }
        tab = request.tab
        switch request.intent {
        case .show:
            break
        case .addInstance:
            editor = .add
        case .editInstance:
            if let id = request.instanceID { editor = .edit(id, focusToken: false) }
        case .updateToken:
            if let id = request.instanceID { editor = .edit(id, focusToken: true) }
        }
    }
}

/// One tab's content at its window size (also used directly by the snapshot catalog).
struct SettingsTabContent: View {
    let model: AppModel
    let tab: SettingsTab
    @Binding var editor: InstanceEditorTarget?

    var body: some View {
        switch tab {
        case .instances:
            InstancesSettingsTab(model: model, editor: $editor)
                .frame(width: Metrics.settingsWidth, height: 470)
        case .notifications:
            NotificationsSettingsTab(model: model)
                .frame(width: Metrics.settingsWidth, height: 620)
        case .general:
            GeneralSettingsTab(model: model)
                .frame(width: Metrics.settingsWidth, height: 470)
        case .about:
            AboutSettingsTab()
                .frame(width: Metrics.settingsWidth, height: 400)
        }
    }
}

#Preview("Settings") {
    SettingsView(model: .preview(.populated))
}
