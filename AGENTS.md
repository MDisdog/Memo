# AGENTS.md — Memo Working Guide

## Repository Layout
- `mac/Sources/` — SwiftUI + AppKit macOS app sources (`MemoApp.swift`, `PlannerView.swift`, `PlannerData.swift`, `AppUpdater.swift`, Desktop Bubbles & Stickies).
- `mac/Tests/PlannerTests.swift` — Unit tests (no Xcode project; compiled directly via `xcrun swiftc`).
- `mac/test.sh` — Runs the full unit test suite.
- `mac/build.sh` — Compiles and ad-hoc signs `Memo.app` (`--fast` uses `-Onone` for quick local iteration; default uses `-O` for releases).
- `mac/ship.sh` — Runs `./mac/test.sh`, commits & pushes `main` with `[skip ci]`, builds a release `Memo.app` locally, publishes a GitHub Release (`Memo-macos-arm64.zip` + `update-manifest.json`), and updates `~/Applications/Memo.app`.
- `.github/workflows/release.yml` — Fallback CI build & release on `macos-15` when changes are pushed directly on GitHub without `[skip ci]`.

## Standard Issue → Fix → Ship Workflow
1. **Check issues:**
   - `gh issue list`
   - `gh issue view <N> --comments`
2. **Develop & test quickly:**
   - Run `./mac/test.sh` after code changes.
   - Use `./mac/build.sh --fast /tmp/Memo-dev.app && open /tmp/Memo-dev.app` for fast visual/UI verification.
3. **Ship in one command (~1 min):**
   - `./mac/ship.sh "Fix #<N>: short summary"`
   - If the fix resolved an issue, close it with a comment referencing the release:
     `gh issue close <N> --comment "Fixed and released in v<short>-b<build>."`

## Hard Guardrails
- **Protect live user data:** NEVER overwrite, seed, or modify `~/Library/Application Support/Memo/Planner.json` or `BubbleSettings.json`. Record `stat` and `shasum -a 256` before and after replacing `~/Applications/Memo.app` to confirm `Planner.json` is untouched.
- **Keep `mac/test.sh` and `mac/build.sh` self-contained:** No external SwiftPM dependencies; any new `.swift` file tested by `PlannerTests.swift` must be listed in `mac/test.sh`.
- **Keep `AppUpdater` manifest schema compatible:** `update-manifest.json` must preserve `shortVersion`, `buildNumber`, `commitSHA`, `assetName`, `sha256`, `publishedAt`, `notes`.
