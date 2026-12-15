# Memo for Mac

A personal macOS planner for tasks, exams, and study sessions, featuring **Desktop Bubbles** and **Desktop Stickies** pinned directly on your desktop.

## Download & Install

1. Download the latest `Memo-macos-arm64.zip` from [GitHub Releases](https://github.com/MDisdog/Memo/releases/latest).
2. Unzip it and move `Memo.app` into `~/Applications/` (or `/Applications/`).
3. Because the release is ad-hoc signed rather than Apple-notarized, if macOS Gatekeeper warns on first launch after a browser download, clear the download quarantine once in Terminal:
   ```sh
   xattr -cr ~/Applications/Memo.app
   ```
   *(Updates installed via Memo's built-in updater clear quarantine automatically.)*

## Auto-Updating ("Check for Updates…")

Every push to `main` (or `v*` tag) triggers GitHub Actions to run the test suite, build `Memo.app`, and publish a new GitHub Release.

Inside **Memo.app**:
- Memo silently checks GitHub Releases on launch and periodically in the background.
- You can also click **Memo → Check for Updates…** in the menu bar at any time.
- When a newer build is available, click **Update & Relaunch** — Memo verifies the SHA-256 checksum and `codesign` signature, swaps `Memo.app` in place, and relaunches automatically.
- Your planner data lives in `~/Library/Application Support/Memo/Planner.json` and is never touched during updates.

## Build, Test & Ship Locally

Requires macOS 14+ and Xcode Command Line Tools (`xcrun swiftc`, `clang`).

```sh
cd mac
./test.sh                              # Run unit tests
./build.sh --fast /tmp/Memo-dev.app    # Fast unoptimized dev build (-Onone)
./build.sh ~/Applications/Memo.app     # Optimized release build (-O)
./ship.sh "Fix #1: description"        # Test, push main, publish GitHub Release, update ~/Applications/Memo.app
```

You can also browse and triage issues from Terminal:

```sh
gh issue list
gh issue view <number>
```

See [mac/README.md](mac/README.md) for architecture and feature notes.
