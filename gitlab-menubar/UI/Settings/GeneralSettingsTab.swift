import GitLabCore
import SwiftUI

/// Settings › General: refresh interval, menu bar count, launch at login.
struct GeneralSettingsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Refresh every", selection: $model.settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
            } header: {
                Text("Refresh")
            } footer: {
                Text("Also refreshes when you open the menu, when your Mac wakes up and when the network changes — for example when you connect to a VPN.")
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Picker("Count", selection: $model.settings.badgeMode) {
                    ForEach(BadgeMode.allCases) { mode in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mode.title)
                            Text(mode.description)
                                .font(Typo.meta)
                                .foregroundStyle(.secondary)
                        }
                        .tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
                LabeledContent("Preview") {
                    MenuBarPreview(badge: model.badge)
                }
            } header: {
                Text("Menu bar")
            }
            Section {
                Toggle("Launch at login", isOn: $model.settings.launchAtLogin)
            } header: {
                Text("Startup")
            }
        }
        .formStyle(.grouped)
    }
}

#Preview("General") {
    GeneralSettingsTab(model: .preview(.populated))
        .frame(width: 620, height: 470)
}
