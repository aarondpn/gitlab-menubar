import AppKit
import GitLabCore
import SwiftUI

/// Settings › Instances: every configured GitLab server with its health, and add/edit/remove.
struct InstancesSettingsTab: View {
    let model: AppModel
    @Binding var editor: InstanceEditorTarget?
    @State private var pendingRemoval: GitLabInstance?
    @State private var failure: GitLabError?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Form {
                Section {
                    if model.instances.isEmpty {
                        emptyRow
                    } else {
                        ForEach(model.instanceSummaries(now: context.date)) { summary in
                            InstanceSettingsRow(
                                summary: summary,
                                onToggle: { setEnabled(summary.instance, $0) },
                                onEdit: { editor = .edit(summary.instance.id, focusToken: false) },
                                onUpdateToken: { editor = .edit(summary.instance.id, focusToken: true) },
                                onRemove: { pendingRemoval = summary.instance }
                            )
                        }
                    }
                } header: {
                    Text("GitLab instances")
                } footer: {
                    HStack(alignment: .top) {
                        Text("One account per instance. Tokens are stored in your Keychain and only sent to their own server.")
                            .font(Typo.meta)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if !model.instances.isEmpty {
                            Button("Add Instance…") { editor = .add }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .environment(\.referenceDate, context.date)
        }
        .confirmationDialog(removalTitle, isPresented: isConfirmingRemoval, presenting: pendingRemoval) { instance in
            Button("Remove", role: .destructive) {
                Task { await model.removeInstance(id: instance.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its token is deleted from the Keychain and its cached merge requests are removed.")
        }
        .alert(failure?.title ?? "", isPresented: isShowingFailure, presenting: failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.explanation)
        }
    }

    private var emptyRow: some View {
        HStack(spacing: Space.l) {
            AppGlyphTile(size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("No instance yet").font(Typo.bodyEmphasized)
                Text("Add your GitLab server to start seeing merge requests.")
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Add Instance…") { editor = .add }
                .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, Space.xs)
    }

    private var removalTitle: String {
        pendingRemoval.map { "Remove “\($0.name)”?" } ?? "Remove instance?"
    }

    private var isConfirmingRemoval: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    private func setEnabled(_ instance: GitLabInstance, _ isEnabled: Bool) {
        Task {
            do throws(GitLabError) { try await model.setInstanceEnabled(instance.id, isEnabled) } catch { failure = error }
        }
    }
}
