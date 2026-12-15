#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
output="${1:-$source_dir/../Memo.app}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/memo-build.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

app="$scratch/Memo.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="$scratch/module-cache"
xcrun swift "$source_dir/MakeIcon.swift" "$app/Contents/Resources/Memo.icns"
arch="$(uname -m)"
box2d_lib="$("$source_dir/build-box2d.sh" "$arch")"
xcrun swiftc -O -target "$arch-apple-macosx14.0" -module-cache-path "$scratch/module-cache" \
  -I"$source_dir/Vendor/box2d/include" \
  "$source_dir"/Sources/*.swift "$box2d_lib" -o "$app/Contents/MacOS/Memo"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
if [[ -n "${MEMO_BUILD_VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $MEMO_BUILD_VERSION" "$app/Contents/Info.plist"
fi
if [[ -n "${MEMO_COMMIT_SHA:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :MemoCommitSHA $MEMO_COMMIT_SHA" "$app/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :MemoCommitSHA string $MEMO_COMMIT_SHA" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p "$(dirname "$output")"
ditto "$app" "$output"
printf '%s\n' "$output"
