# Memo for Mac

> **Your tasks, exams, and study sessions — pinned straight onto your macOS desktop as Apple Liquid Glass bubbles or customizable stickies.**

Memo is a native macOS planner built with SwiftUI and AppKit to keep tasks, exams, and study sessions in one calm place — while bringing what matters most directly onto your desktop.

## Download & Install

1. Download the latest `Memo-macos-arm64.zip` from **[GitHub Releases](https://github.com/MDisdog/Memo/releases/latest)**.
2. Unzip it and move `Memo.app` into `~/Applications/` (or `/Applications/`).
3. Because releases are ad-hoc signed rather than Apple-notarized, if macOS Gatekeeper warns on first launch after a browser download, clear quarantine once in Terminal:
   ```sh
   xattr -cr ~/Applications/Memo.app
   ```
   *(Updates installed via Memo's built-in updater clear quarantine automatically.)*

## Highlights

### Desktop Bubbles *(Apple Liquid Glass)*
- **Floating Glass UI:** Pin any open task, exam, or memo to your desktop as translucent, crystal-clear bubbles (native Liquid Glass on macOS 26+, frosted glass fallback on macOS 14–25) that stay alive even after you close the main Memo window.
- **Smooth 2D Physics & Cohesion:** Powered by Box2D — drag or flick bubbles to collide elastically and bounce cleanly off screen edges, with realistic meniscus-style cohesion when bubbles rest against borders or each other.
- **MacBook Tilt Gravity:** Tilt your MacBook to let bubbles roll toward the low side using the built-in tilt sensor (with an interactive Virtual Tilt dial for desktop Macs).
- **Urgency at a Glance:** Bubbles grow as deadlines approach or pass, and scale up for high-priority tasks and *Summative* exams.
- **Pop to Complete:** Press, hold, and release the wooden stick in the top-left corner to launch it across the desktop, pierce a bubble, and check the task off.
- **Fully Customizable:** Tune colors (global or per-bubble), transparency, and base size, and toggle any behavior independently in **Desktop Bubbles & Stickies…** (`⇧⌘B`).

### Desktop Stickies
- **Switch Anytime:** Prefer classic notes over bubbles? Toggle between **Desktop Bubbles** and **Desktop Stickies** from the menu bar or settings.
- **Made to Match Your Desktop:** Choose from 5 one-click presets (*Classic Yellow, Frosted Glass, Dark Slate, Notebook, Ghost Minimal*), 4 surface styles (*Classic Paper, Frosted Glass, Translucent, Minimal*), 5 font styles (including *Handwritten* with optional ruled lines), custom colors, transparency, borders, shadows, and corner radius — with smooth dragging and direct resizing.

### All-in-One Study & Task Planner
- **Focused Views:** *Today* (overdue, due today, and undated with one-click *Plan today*), *This Week* (daily grouping with exam & study summaries), *Projects*, *Tasks*, *Exams*, *Study*, and *All Entries*.
- **Exam & Review Tracking:** Next-exam countdowns, built-in (*Summative, Formative, Homework, Project*) and custom colored tags, and linked review sessions tracking planned vs. actual study minutes.
- **Structured & Safe:** Repeating schedules (daily to yearly), attached sub-tasks, macOS local deadline notifications (delivered even after Memo quits), instant Undo (`⌘Z`), 30-snapshot automatic version history, and local JSON import/export.

## Auto-Updating ("Check for Updates…")

- Memo checks GitHub Releases automatically on launch and in the background, or anytime via **Memo → Check for Updates…**.
- Click **Update & Relaunch** — Memo verifies the SHA-256 checksum and `codesign` signature, swaps `Memo.app` in place, and relaunches automatically.
- Your data stays local in `~/Library/Application Support/Memo/Planner.json` and is never touched during updates.

## Build, Test & Ship Locally

Requires macOS 14+ and Xcode Command Line Tools (`xcrun swiftc`, `clang`).

```sh
cd mac
./test.sh                              # Run unit tests
./build.sh --fast /tmp/Memo-dev.app    # Fast unoptimized dev build (-Onone)
./build.sh ~/Applications/Memo.app     # Optimized release build (-O)
./ship.sh "Fix #1: description"        # Test, push main, publish GitHub Release, update ~/Applications/Memo.app
```

Browse and triage issues from Terminal:

```sh
gh issue list
gh issue view <number>
```

See [mac/README.md](mac/README.md) for detailed architecture and version history notes.
