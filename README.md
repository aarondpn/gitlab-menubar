<h1 align="center">GitLab Menubar</h1>

<p align="center">
  Your GitLab merge requests in the macOS menu bar.<br/>
  See what needs you, without opening the web UI.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/License-MIT-yellow?style=for-the-badge&logo=opensourceinitiative&logoColor=white" alt="License">
</p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="440" alt="Merge requests grouped into Needs attention, Waiting on others and Drafts">
</p>

---

## What it does

- **One inbox.** Every open merge request you author, are assigned to or review, sorted by whose turn it is: *Needs attention*, *Waiting on others*, *Drafts*.
- **The reason up front.** "Review requested", "Pipeline failed", "3 unresolved threads", "Ready to merge".
- **Status at a glance.** Pipeline, approvals, open threads, conflicts and draft state on every row.
- **Notifications you choose.** Review requests, failed pipelines, approvals, merges and more, each with its own switch.
- **Several GitLab servers.** gitlab.com and self-managed, side by side.
- **Read-only.** It needs a token with the `read_api` scope and never changes anything.

## Install

```bash
brew tap aarondpn/tap
brew install --cask gitlab-menubar
```

Or download the DMG from [Releases](https://github.com/aarondpn/gitlab-menubar/releases/latest) and drag the app to `/Applications`. The app is ad-hoc signed, so a manual download needs `xattr -dr com.apple.quarantine /Applications/GitLabMenubar.app` once.

## Set up

1. Click the merge icon in the menu bar and choose **Connect GitLab…**.
2. Enter your server address and paste a personal access token with the `read_api` scope. **Create Token…** opens the right page on your server.
3. Press **Check Connection**, then **Add Instance**.

<p align="center">
  <img src="docs/screenshots/add-instance.png" width="460" alt="Adding an instance: the connection check shows the token owner, GitLab version, scopes and expiry">
</p>

When your server can't be reached, the last known state stays visible until it is back.

<p align="center">
  <img src="docs/screenshots/unreachable.png" width="440" alt="Server unreachable: the last known merge requests stay visible">
</p>

## Keyboard

| Key | Action |
|---|---|
| ↑ / ↓ | Move |
| Return | Open in browser |
| ⌘C | Copy link |
| ⌘F | Search |
| ⌘R | Refresh |
| ⌘, | Settings |

## Privacy

- Your token is stored in the macOS Keychain and only ever sent to its own GitLab server, over HTTPS.
- No analytics, no crash reporter. Everything else stays on your Mac.
- After an update macOS may ask once for Keychain access. Choose *Always Allow*.

## Build from source

Requires Xcode 26 or newer. No third-party dependencies.

```bash
git clone https://github.com/aarondpn/gitlab-menubar.git
cd gitlab-menubar
open gitlab-menubar.xcodeproj
```

Tests: `swift test --package-path Packages/GitLabKit`. Run the app with `--demo` to try it on sample data.

## License

[MIT](LICENSE) © 2026 aarondpn. Not affiliated with or endorsed by GitLab Inc.
