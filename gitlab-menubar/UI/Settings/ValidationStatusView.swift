import GitLabCore
import SwiftUI

/// Live result of checking the base URL + token: who you are, version, scopes, expiry — or
/// exactly what went wrong.
struct ValidationStatusView: View {
    let phase: InstanceEditorModel.Phase
    var instance: GitLabInstance?
    @Environment(\.referenceDate) private var now

    var body: some View {
        switch phase {
        case .idle(let message):
            Label(message, systemImage: "info.circle")
                .font(Typo.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .validating(let host):
            HStack(spacing: Space.m) {
                ProgressView().controlSize(.small)
                Text("Checking \(host)…")
                    .foregroundStyle(.secondary)
            }
            .font(Typo.callout)
            .accessibilityElement(children: .combine)
        case .valid(let validation):
            ValidatedConnection(user: validation.user, avatarURL: instance.flatMap { LinkPolicy.fetchURL(validation.user.avatarURL, for: $0) },
                                version: validation.gitLabVersion, scopes: validation.scopes,
                                expiry: validation.expiryInfo(checkedAt: now).status(now: now), expiresAt: validation.expiresAt,
                                headline: validation.hasRequiredScope ? "Connected as \(validation.user.displayName)" : "Token can't read the API",
                                isOK: validation.hasRequiredScope)
        case .stored(let summary):
            if let user = summary.user {
                ValidatedConnection(user: user, avatarURL: LinkPolicy.fetchURL(user.avatarURL, for: summary.instance), version: summary.gitLabVersion,
                                    scopes: nil, expiry: summary.tokenExpiryStatus, expiresAt: summary.tokenExpiry?.expiresAt,
                                    headline: "Signed in as \(user.displayName)", isOK: summary.health != .authProblem,
                                    note: "The saved token is kept. Paste a new token to replace it.")
            } else {
                Label("The saved token is kept. Paste a new token to replace it.", systemImage: "info.circle")
                    .font(Typo.callout)
                    .foregroundStyle(.secondary)
            }
        case .failed(let error):
            ValidationFailure(error: error)
        }
    }
}

/// What went wrong while validating or saving.
struct ValidationFailure: View {
    let error: GitLabError

    var body: some View {
        HStack(alignment: .top, spacing: Space.ml) {
            Image(systemName: error.isAuthenticationProblem ? "xmark.octagon.fill" : error.symbolName)
                .font(.system(size: 16))
                .foregroundStyle(error.isConnectivityProblem ? Tone.warning.foreground : Tone.critical.foreground)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(error.title).font(Typo.bodyEmphasized)
                Text(error.explanation)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

}

private struct ValidatedConnection: View {
    let user: GitLabUser
    let avatarURL: URL?
    let version: String?
    let scopes: [String]?
    let expiry: TokenExpiryStatus
    let expiresAt: Date?
    let headline: String
    let isOK: Bool
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.ml) {
            HStack(spacing: Space.ml) {
                AvatarView(user: user, url: avatarURL, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(headline).font(Typo.bodyEmphasized)
                    Text(user.handle + (version.map { " · GitLab " + $0 } ?? ""))
                        .font(Typo.meta)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isOK ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(isOK ? Tone.success.foreground : Tone.critical.foreground)
                    .accessibilityLabel(isOK ? "Valid" : "Problem")
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.l, verticalSpacing: Space.s) {
                if let scopes {
                    GridRow {
                        Text("Scopes").foregroundStyle(.secondary)
                        ScopeList(scopes: scopes)
                    }
                }
                GridRow {
                    Text("Expires").foregroundStyle(.secondary)
                    Text(expiryText)
                        .foregroundStyle(expiryTone == .neutral ? Color.primary : expiryTone.foreground)
                }
            }
            .font(Typo.meta)
            if let note {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var expiryText: String {
        let date = expiresAt.map { $0.formatted(date: .abbreviated, time: .omitted) }
        switch expiry {
        case .noExpiry: return "Never"
        case .valid(let days): return (date ?? "") + " (in \(days) days)"
        case .expiringSoon(let days): return (date ?? "") + (days == 1 ? " — tomorrow" : " — in \(days) days")
        case .expired: return "Expired" + (date.map { " on " + $0 } ?? "")
        }
    }

    private var expiryTone: Tone {
        switch expiry {
        case .expiringSoon: .warning
        case .expired: .critical
        default: .neutral
        }
    }
}

private struct ScopeList: View {
    let scopes: [String]

    var body: some View {
        let sufficient = !Set(scopes.map { $0.lowercased() }).isDisjoint(with: TokenValidation.sufficientScopes)
        HStack(spacing: Space.xs) {
            ForEach(scopes, id: \.self) { scope in
                let isKey = TokenValidation.sufficientScopes.contains(scope.lowercased())
                Text(scope)
                    .font(Typo.caption.weight(.medium).monospaced())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill((isKey ? Tone.success : Tone.neutral).fill(.standard)))
                    .foregroundStyle(isKey ? Tone.success.foreground : Palette.neutral)
            }
            if !sufficient {
                Label("needs read_api", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tone.critical.foreground)
            }
        }
    }
}
