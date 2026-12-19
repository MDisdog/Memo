#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
swift_opt="-O"
output=""
for arg in "$@"; do
  case "$arg" in
    --fast)
      swift_opt="-Onone"
      ;;
    -*)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--fast] [output-app-path]" >&2
      exit 1
      ;;
    *)
      if [[ -n "$output" ]]; then
        echo "Unexpected extra argument: $arg" >&2
        exit 1
      fi
      output="$arg"
      ;;
  esac
done
output="${output:-$source_dir/../Memo.app}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/memo-build.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

app="$scratch/Memo.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
export CLANG_MODULE_CACHE_PATH="$scratch/module-cache"
xcrun swift "$source_dir/MakeIcon.swift" "$app/Contents/Resources/Memo.icns"
arch="$(uname -m)"
box2d_lib="$("$source_dir/build-box2d.sh" "$arch")"
xcrun swiftc "$swift_opt" -target "$arch-apple-macosx14.0" -module-cache-path "$scratch/module-cache" \
  -I"$source_dir/Vendor/box2d/include" \
  "$source_dir"/Sources/*.swift "$box2d_lib" -o "$app/Contents/MacOS/Memo"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
repo_root="$(cd "$source_dir/.." && pwd)"
build_version="${MEMO_BUILD_VERSION:-}"
commit_sha="${MEMO_COMMIT_SHA:-}"
if git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  is_dirty=0
  if [[ -n "$(git -C "$repo_root" status --porcelain)" ]]; then
    is_dirty=1
  fi
  if [[ -z "$build_version" ]]; then
    plist_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source_dir/Info.plist")"
    commit_count="$(git -C "$repo_root" rev-list --count HEAD)"
    computed_build=$(( commit_count + 100 + is_dirty ))
    if [[ "$plist_build" -gt "$computed_build" ]]; then
      build_version="$plist_build"
    else
      build_version="$computed_build"
    fi
  fi
  if [[ -z "$commit_sha" ]]; then
    commit_sha="$(git -C "$repo_root" rev-parse --short HEAD)"
    if [[ "$is_dirty" -eq 1 ]]; then
      commit_sha="${commit_sha}-dirty"
    fi
  fi
fi
if [[ -n "$build_version" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_version" "$app/Contents/Info.plist"
fi
if [[ -n "$commit_sha" ]]; then
  /usr/libexec/PlistBuddy -c "Set :MemoCommitSHA $commit_sha" "$app/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :MemoCommitSHA string $commit_sha" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mkdir -p "$(dirname "$output")"
ditto "$app" "$output"
printf '%s\n' "$output"
