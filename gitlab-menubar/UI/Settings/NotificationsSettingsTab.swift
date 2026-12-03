import AppKit
import GitLabCore
import SwiftUI

/// Settings › Notifications: permission, master switch, one toggle per event, sound, test.
struct NotificationsSettingsTab: View {
    @Bindable var model: AppModel
    @State private var isSendingTest = false

    var body: some View {
        Form {
            Section {
                permissionRow
            }
            Section {
                Toggle("Show notifications", isOn: $model.settings.notifications.isEnabled)
                Toggle("Play sound", isOn: $model.settings.notifications.playSound)
                    .disabled(!model.settings.notifications.isEnabled)
            }
            Section {
                ForEach(MergeRequestEvent.Kind.allCases) { kind in
                    Toggle(isOn: $model.settings.notifications[kind]) {
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.settingsTitle)
                                Text(kind.settingsDescription)
                                    .font(Typo.meta)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: kind.symbolName)
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                        }
                    }
                }
            } header: {
                Text("Notify me when")
            }
            .disabled(!model.settings.notifications.isEnabled)
            Section {
                HStack {
                    Text("Check how notifications look on this Mac.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Send Test Notification") {
                        isSendingTest = true
                        Task {
                            await model.sendTestNotification()
                            isSendingTest = false
                        }
                    }
                    .disabled(!model.notificationAuthorization.canDeliver || !model.settings.notifications.isEnabled || isSendingTest)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var permissionRow: some View {
        let authorization = model.notificationAuthorization
        let (symbol, tone, detail): (String, Tone, String) = switch authorization {
        case .authorized: ("checkmark.circle.fill", .success, "Notifications are allowed in System Settings.")
        case .provisional: ("bell.badge", .progress, "Notifications are delivered quietly to Notification Center.")
        case .denied: ("bell.slash.fill", .warning, "Turned off for GitLab Menubar. Allow them in System Settings to get notified.")
        case .notDetermined: ("bell", .neutral, "macOS will ask you once to allow notifications.")
        }
        return HStack(spacing: Space.l) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(tone.foreground)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(authorization.title).font(Typo.bodyEmphasized)
                Text(detail)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if authorization == .notDetermined {
                Button("Allow Notifications…") {
                    Task { await model.requestNotificationPermission() }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Open System Settings") { BrowserLink.openNotificationSettings() }
            }
        }
        .padding(.vertical, Space.xxs)
    }
}

#Preview("Notifications") {
    NotificationsSettingsTab(model: .preview(.populated))
        .frame(width: 620, height: 620)
}
