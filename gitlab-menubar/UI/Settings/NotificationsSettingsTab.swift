import AppKit
import GitLabCore
import SwiftUI

/// Settings › Notifications: permission, master switch, one toggle per event, sound, test.
struct NotificationsSettingsTab: View {
    @Bindable var model: AppModel
    @State private var isSendingTest = false
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        Form {
            permissionSection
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
        // The user may change the permission in System Settings and come back.
        .task { await model.refreshNotificationAuthorization() }
        .onChange(of: appearsActive) { _, isActive in
            guard isActive else { return }
            Task { await model.refreshNotificationAuthorization() }
        }
    }

    private var permissionSection: some View {
        Section {
            permissionRow
            if let notice = model.notificationPermissionNotice {
                NotificationPermissionNoticeView(notice: notice, onRetry: requestPermission)
                    .padding(.vertical, Space.xxs)
            }
        }
    }

    /// Shown while a request is in flight: where macOS asks, and what to choose.
    private static let requestingHint =
        "macOS asks with a notification in the top-right corner of your screen. Choose Allow there."

    /// macOS refused the last request without asking (the status is still "not determined").
    private var isRefused: Bool {
        model.notificationPermissionNotice?.kind == .refusedWithoutAsking
    }

    private var permissionTitle: String {
        if model.isRequestingNotificationPermission { return "Waiting for your choice" }
        return isRefused ? "Not allowed yet" : model.notificationAuthorization.title
    }

    private var permissionAppearance: (symbol: String, tone: Tone, detail: String) {
        if model.isRequestingNotificationPermission { return ("bell.badge", Tone.progress, Self.requestingHint) }
        switch model.notificationAuthorization {
        case .authorized:
            return ("checkmark.circle.fill", Tone.success, "Notifications are allowed in System Settings.")
        case .provisional:
            return ("bell.badge", Tone.progress, "Notifications are delivered quietly to Notification Center.")
        case .denied:
            return ("bell.slash.fill", Tone.warning, Self.deniedDetail)
        case .notDetermined:
            if isRefused { return ("bell.slash", Tone.neutral, "Notifications stay off until macOS lets you choose.") }
            return ("bell", Tone.neutral, Self.notRequestedDetail)
        }
    }

    private static let notRequestedDetail =
        "macOS will ask you once, with a notification in the top-right corner of the screen."

    private static let deniedDetail =
        "Turned off for GitLab Menubar. To get notified, open System Settings › Notifications › GitLab Menubar and turn on Allow notifications."

    private var permissionRow: some View {
        let appearance = permissionAppearance
        return HStack(spacing: Space.l) {
            Image(systemName: appearance.symbol)
                .font(.system(size: 20))
                .foregroundStyle(appearance.tone.foreground)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(permissionTitle).font(Typo.bodyEmphasized)
                Text(appearance.detail)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            permissionAction
        }
        .padding(.vertical, Space.xxs)
    }

    /// The row's button. Hidden after a refusal: the notice below carries the actions then.
    @ViewBuilder private var permissionAction: some View {
        if model.isRequestingNotificationPermission {
            Button {} label: {
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for macOS…")
                }
            }
            .disabled(true)
        } else if isRefused {
            EmptyView()
        } else if model.notificationAuthorization == .notDetermined {
            Button("Allow Notifications…", action: requestPermission)
                .buttonStyle(.borderedProminent)
        } else {
            Button("Open System Settings") { BrowserLink.openNotificationSettings() }
        }
    }

    private func requestPermission() {
        Task { await model.requestNotificationPermission() }
    }
}

#Preview("Notifications") {
    NotificationsSettingsTab(model: .preview(.populated))
        .frame(width: 620, height: 620)
}

#Preview("Notifications refused by macOS") {
    NotificationsSettingsTab(model: .preview(.notificationsRefusedOutsideApplications))
        .frame(width: 620, height: 620)
}
