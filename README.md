<h1 align="center">GitLab Menubar</h1>

<p align="center">
  Your GitLab merge requests in the macOS menu bar.<br/>
  See what needs your review, how your pipelines are doing and what's ready to merge, without opening the web UI.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-000000?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/SwiftUI-MenuBarExtra-007AFF?style=for-the-badge&logo=swift&logoColor=white" alt="SwiftUI">
</p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="440" alt="The popover: merge requests grouped into Needs attention, Waiting on others and Drafts">
</p>

---

## Why

GitLab's web UI is fine for working on a merge request, but not for keeping track of all of them. Finding out what is assigned to you, where your review is wanted, which pipeline just failed, which threads are still open and what is still a draft takes a handful of pages and filters. GitLab Menubar is what I built instead.

- One click in the menu bar shows every open merge request you author, are assigned to or review, across all your GitLab instances.
- It sorts them by whose turn it is: **Needs attention** (the ball is in your court), **Waiting on others**, and **Drafts**, each with the reason up front ("Review requested", "Pipeline failed", "3 unresolved threads", "Ready to merge").
- Notifications for the changes you care about, and nothing else.
- Read-only. It needs a token with the `read_api` scope and never changes anything on your server.

## Features

| | |
|---|---|
| **Attention inbox** | Review requests, failed pipelines, conflicts, needed rebases, unresolved threads, requested changes and ready-to-merge merge requests come first, with the most urgent reason as a chip. |
| **Status at a glance** | Pipeline state, approvals (`1/2` on Premium/Ultimate, approver count on Free), unresolved threads, conflicts, draft state and labels on every row. |
| **Filters and search** | All / To review / Mine, an instance filter when you have more than one, and search across titles, projects, branches, authors and references. |
| **Keyboard first** | ↑/↓ to move, Return to open, ⌘C copy link, ⌘R refresh, ⌘F search, ⌘, settings, Esc to close. |
| **Notifications** | Review requested (or requested again), pipeline failed or fixed, approved, changes requested, new unresolved threads, ready to merge, conflicts, merged or closed, assigned to you, token expiring soon. Each one can be turned off. |
| **Several instances** | gitlab.com and self-managed servers side by side, including installs under a path like `https://example.com/gitlab`. One account per instance. |
| **Built for VPNs** | An unreachable server is a normal state: the last known data stays visible, marked as out of date, and the app refreshes as soon as the network changes. |
| **Menu bar badge** | Count of merge requests that need you, review requests only, or no number at all. |

## Installation

### Homebrew (recommended)

```bash
brew tap aarondpn/tap
brew install --cask gitlab-menubar
```

The cask is bumped automatically on every release.

### Manual download

Grab the latest build from [GitHub Releases](https://github.com/aarondpn/gitlab-menubar/releases/latest), open the DMG, drag `GitLabMenubar.app` to `/Applications`, and launch it.

The app is ad-hoc signed, not notarized. If macOS refuses to open a manually downloaded copy, remove the quarantine flag once (the Homebrew cask does this for you):

```bash
xattr -dr com.apple.quarantine /Applications/GitLabMenubar.app
```

### Build from source

Requires Xcode 26+. There are no third-party dependencies.

```bash
git clone https://github.com/aarondpn/gitlab-menubar.git
cd gitlab-menubar
open gitlab-menubar.xcodeproj
```

Or from the CLI:

```bash
xcodebuild -project gitlab-menubar.xcodeproj \
           -target gitlab-menubar \
           -configuration Release \
           SYMROOT="$PWD/build" \
           CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" \
           build
```

The logic lives in the `GitLabKit` package and is tested on its own:

```bash
swift test --package-path Packages/GitLabKit
```

Two launch arguments help when working on the UI: `--demo` runs the app on built-in sample data (no network, no Keychain, no real settings), optionally with `--demo-scenario <name>` (for example `unreachableStale` or `tokenInvalid`), and `--render-snapshots <dir>` renders every popover and settings state to PNG files and quits.

## Getting started

1. Click the merge icon in the menu bar and choose **Connect GitLab…**.
2. Enter the address of your GitLab server, for example `https://gitlab.example.com` (only `https://` addresses are accepted).
3. Create a personal access token: **Create Token…** opens your server's token page with the name and scope filled in. Otherwise go to *Avatar → Edit profile → Access tokens → Add new token*, give it a name, pick an expiry date and tick **only** `read_api`.
4. Paste the token and press **Check Connection**. The sheet shows who the token belongs to, the GitLab version, the token's scopes and when it expires. Nothing is sent to the server before you check or add the instance.
5. **Add Instance**. Your merge requests show up a moment later.

<p align="center">
  <img src="docs/screenshots/add-instance.png" width="460" alt="Adding an instance: the connection check shows the token owner, GitLab version, scopes and expiry">
</p>

More instances, renaming, a new address or a new token: *Settings → Instances*. The app warns you a week before a token expires.

## Notifications

On first use macOS asks whether GitLab Menubar may send notifications; you can change that later in *System Settings → Notifications*. In *Settings → Notifications* you pick which changes notify you and can send a test notification.

The first fetch of an instance is a baseline and never notifies, and the last state is saved, so relaunching the app does not repeat old news. If one refresh brings more than four changes, you get a single summary instead of a burst. Clicking a notification opens the merge request in your browser.

## Privacy & security

- **Read-only.** The app only reads through GitLab's GraphQL API (plus one REST call that reads the token's own scopes and expiry). It needs nothing beyond `read_api`.
- **Your token stays in your Keychain.** Tokens are stored as generic passwords in the macOS Keychain, never in preferences or logs, and are only ever sent to the instance they belong to, over HTTPS. Redirects to other hosts are refused, and avatars from other hosts are loaded without any credentials.
- **Keychain prompt after updates.** Releases are ad-hoc signed, so after an update macOS may ask once whether GitLab Menubar may read its Keychain items. Choose *Always Allow*. If you deny it, the instance shows "Token unavailable" until you try again or enter the token anew.
- **Links are checked.** The app only opens `https` links on your instance's own address, whatever the server sends.
- **Local data.** Instances and settings live in the app's preferences; the last fetched merge requests are cached in `~/Library/Application Support/com.aarondpn.gitlab-menubar/` so the menu has content right after launch. There is no analytics and no crash reporter. Removing an instance deletes its token and cached data.

## VPN behaviour

Many GitLab servers are only reachable through a VPN, so "can't reach the server" is treated as an everyday state rather than an error:

- The last known merge requests stay visible, marked as out of date, with a short note to check the VPN. The menu bar icon dims while every instance is unreachable.
- The app retries with a growing back-off instead of hammering the server, and refreshes right away when the network changes (for example when the VPN connects), when your Mac wakes up, and when you open the menu with data older than a few seconds.
- Requests time out after 15 seconds, so a dead connection never blocks the menu.

<p align="center">
  <img src="docs/screenshots/unreachable.png" width="440" alt="Instance unreachable: last known data shown as out of date">
</p>

## Not affiliated with GitLab

GitLab is a trademark of GitLab Inc. This project is not affiliated with or endorsed by GitLab Inc.

## License

[MIT](LICENSE) © 2026 aarondpn
