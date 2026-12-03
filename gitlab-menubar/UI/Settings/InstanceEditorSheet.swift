import AppKit
import GitLabCore
import SwiftUI

/// Add / edit an instance with live validation.
struct InstanceEditorSheet: View {
    @State private var editor: InstanceEditorModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, url, token }

    init(appModel: AppModel, target: InstanceEditorTarget) {
        _editor = State(initialValue: InstanceEditorModel(appModel: appModel, target: target))
    }

    init(editor: InstanceEditorModel) {
        _editor = State(initialValue: editor)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                Section {
                    TextField("Name", text: $editor.name, prompt: Text("Work"))
                        .focused($focus, equals: .name)
                    VStack(alignment: .trailing, spacing: Space.xs) {
                        TextField("Base URL", text: $editor.baseURLText, prompt: Text(verbatim: "https://gitlab.example.com"))
                            .focused($focus, equals: .url)
                            .textContentType(.URL)
                            .onSubmit(editor.checkConnection)
                        if let problem = editor.urlProblem {
                            Text(problem)
                                .font(Typo.meta)
                                .foregroundStyle(Tone.critical.foreground)
                        }
                    }
                } header: {
                    Text("Server")
                }
                Section {
                    SecureField("Access token", text: $editor.token, prompt: Text(editor.isEditing ? "Unchanged" : "Paste token"))
                        .focused($focus, equals: .token)
                        .onSubmit(editor.checkConnection)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Needs the read_api scope. The token is stored in your Keychain.")
                            .font(Typo.meta)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.m)
                        Button("Create Token…") { BrowserLink.open(editor.createTokenURL) }
                        .disabled(editor.createTokenURL == nil)
                        .help("Opens your GitLab's token page with the name and read_api scope filled in")
                    }
                } header: {
                    Text("Personal access token")
                }
                Section {
                    HStack(alignment: .top, spacing: Space.m) {
                        Group {
                            if let error = editor.saveError {
                                ValidationFailure(error: error)
                            } else {
                                ValidationStatusView(phase: editor.phase, instance: editor.previewInstance ?? editedInstance)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if showsCheckButton {
                            Button("Check Connection", action: editor.checkConnection)
                                .disabled(!editor.canCheck)
                                .help("Sends the token to this address to see who it belongs to")
                        }
                    }
                } header: {
                    Text("Connection")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            footer
        }
        .frame(width: Metrics.sheetWidth)
        .frame(minHeight: 500, idealHeight: 540)
        .onAppear {
            focus = editor.focusesToken ? .token : (editor.isEditing ? .name : .url)
        }
        .onDisappear { editor.discardSecrets() }
    }

    /// The check button shows while there is something to check (not for a stored connection or a success).
    private var showsCheckButton: Bool {
        switch editor.phase {
        case .valid, .stored: false
        case .idle, .validating, .failed: !editor.token.isEmpty
        }
    }

    private var editedInstance: GitLabInstance? {
        if case .edit(let instance) = editor.mode { return instance }
        return nil
    }

    private var header: some View {
        HStack(spacing: Space.l) {
            AppGlyphTile(size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(editor.title).font(Typo.headline)
                Text(editor.isEditing ? "Change the name, address or token." : "Connect GitLab Menubar to your GitLab server.")
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, Space.xl + 4)
        .padding(.top, Space.xl + 2)
        .padding(.bottom, Space.xs)
    }

    private var footer: some View {
        HStack(spacing: Space.m) {
            if editor.isSaving {
                ProgressView().controlSize(.small)
                Text(editor.isEditing ? "Saving…" : "Connecting…")
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) {
                editor.discardSecrets()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button(editor.saveTitle) {
                Task {
                    if await editor.save() { dismiss() }
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!editor.canSave)
        }
        .padding(.horizontal, Space.xl + 4)
        .padding(.vertical, Space.l + 2)
    }
}
