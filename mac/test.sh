#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/memo-tests.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

arch="$(uname -m)"
box2d_lib="$("$source_dir/build-box2d.sh" "$arch")"

xcrun swiftc -O -target "$arch-apple-macosx14.0" \
  -module-cache-path "$scratch/module-cache" \
  -I"$source_dir/Vendor/box2d/include" \
  "$source_dir/Sources/PlannerData.swift" \
  "$source_dir/Sources/PlannerNotifications.swift" \
  "$source_dir/Sources/BubbleModels.swift" \
  "$source_dir/Sources/StickyModels.swift" \
  "$source_dir/Sources/StarModels.swift" \
  "$source_dir/Sources/StarPhysics.swift" \
  "$source_dir/Sources/StarRenderer.swift" \
  "$source_dir/Sources/BubblePhysics.swift" \
  "$source_dir/Sources/BubbleCohesionGeometry.swift" \
  "$source_dir/Sources/BubbleOpticsRenderer.swift" \
  "$source_dir/Sources/BubbleStick.swift" \
  "$source_dir/Sources/BubbleTiltProvider.swift" \
  "$source_dir/Sources/AppUpdater.swift" \
  "$source_dir/Sources/MainMenuStabilizer.swift" \
  "$source_dir/Tests/PlannerTests.swift" \
  "$box2d_lib" \
  -o "$scratch/planner-tests"

"$scratch/planner-tests"
