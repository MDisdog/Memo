#!/usr/bin/env bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$source_dir/.." && pwd)"

install_local=1
commit_msg=""

for arg in "$@"; do
  case "$arg" in
    --no-install)
      install_local=0
      ;;
    -h|--help)
      cat <<'EOF'
Usage: ./mac/ship.sh [--no-install] ["Commit message"]

Runs unit tests, pushes main to GitHub, builds a release Memo.app locally,
publishes a GitHub Release with Memo-macos-arm64.zip + update-manifest.json,
and updates ~/Applications/Memo.app (unless --no-install is passed).
EOF
      exit 0
      ;;
    -*)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
    *)
      if [[ -n "$commit_msg" ]]; then
        echo "Error: Pass a single commit message in quotes." >&2
        exit 1
      fi
      commit_msg="$arg"
      ;;
  esac
done

cd "$repo_root"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Error: $repo_root is not a git repository." >&2
  exit 1
fi

branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$branch" != "main" ]]; then
  echo "Error: ship.sh must run on branch 'main' (currently '$branch')." >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "Error: GitHub CLI is not authenticated. Run: gh auth login" >&2
  exit 1
fi

has_changes=0
if [[ -n "$(git status --porcelain)" ]]; then
  has_changes=1
fi

if [[ "$has_changes" -eq 1 && -z "$commit_msg" ]]; then
  echo "Error: Uncommitted changes detected. Provide a commit message:" >&2
  echo "  ./mac/ship.sh \"Fix #1: short description\"" >&2
  exit 1
fi

echo "==> Running unit tests..."
"$source_dir/test.sh"

if [[ "$has_changes" -eq 1 ]]; then
  if [[ "$commit_msg" != *"[skip ci]"* ]]; then
    commit_msg="$commit_msg [skip ci]"
  fi
  echo "==> Committing changes..."
  git add -A
  git commit -m "$commit_msg"
fi

echo "==> Pushing main to origin..."
git push origin main

SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source_dir/Info.plist")"
PLIST_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source_dir/Info.plist")"
COMMIT_COUNT="$(git rev-list --count HEAD)"
COMPUTED_BUILD=$(( COMMIT_COUNT + 100 ))
if [[ "$PLIST_BUILD" -gt "$COMPUTED_BUILD" ]]; then
  BUILD_NUMBER="$PLIST_BUILD"
else
  BUILD_NUMBER="$COMPUTED_BUILD"
fi
HEAD_SHA="$(git rev-parse HEAD)"
COMMIT_SHA="$(git rev-parse --short HEAD)"
COMMIT_SUBJECT="$(git log -1 --pretty=%s | sed 's/ *\[skip ci\]$//')"
RELEASE_TAG="v${SHORT_VERSION}-b${BUILD_NUMBER}"

stage="$(mktemp -d "${TMPDIR:-/tmp}/memo-ship.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT

echo "==> Building release Memo.app ($RELEASE_TAG)..."
MEMO_BUILD_VERSION="$BUILD_NUMBER" MEMO_COMMIT_SHA="$COMMIT_SHA" \
  "$source_dir/build.sh" "$stage/Memo.app"
codesign --verify --strict "$stage/Memo.app"

ARCH="$(uname -m)"
ASSET_NAME="Memo-macos-${ARCH}.zip"
ditto -c -k --sequesterRsrc --keepParent "$stage/Memo.app" "$stage/$ASSET_NAME"

export SHORT_VERSION BUILD_NUMBER COMMIT_SHA COMMIT_SUBJECT ASSET_NAME STAGE_DIR="$stage"
export SHA256="$(shasum -a 256 "$stage/$ASSET_NAME" | awk '{print $1}')"
export PUBLISHED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

python3 - <<'PY'
import json, os

short_version = os.environ["SHORT_VERSION"]
build_number = int(os.environ["BUILD_NUMBER"])
commit_sha = os.environ["COMMIT_SHA"]
commit_subject = os.environ["COMMIT_SUBJECT"].strip()
asset_name = os.environ["ASSET_NAME"]
sha256 = os.environ["SHA256"]
published_at = os.environ["PUBLISHED_AT"]
stage_dir = os.environ["STAGE_DIR"]

notes = f"Latest build from commit {commit_sha}: {commit_subject}"
manifest = {
    "shortVersion": short_version,
    "buildNumber": build_number,
    "commitSHA": commit_sha,
    "assetName": asset_name,
    "sha256": sha256,
    "publishedAt": published_at,
    "notes": notes,
}
with open(os.path.join(stage_dir, "update-manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")

release_notes = (
    f"## Memo v{short_version} (build {build_number})\n\n"
    f"- **Commit:** `{commit_sha}` — {commit_subject}\n"
    f"- **Archive:** `{asset_name}`\n"
    f"- **SHA-256:** `{sha256}`\n\n"
    "### Install & First Launch (macOS Gatekeeper)\n\n"
    "**One-line Terminal install (recommended — no Gatekeeper popup):**\n"
    "```sh\n"
    "curl -fL https://github.com/MDisdog/Memo/releases/latest/download/Memo-macos-arm64.zip -o /tmp/Memo.zip && ditto -xk /tmp/Memo.zip /Applications && rm -f /tmp/Memo.zip && open /Applications/Memo.app\n"
    "```\n\n"
    "**If downloaded via browser and macOS only shows \"Move to Trash\" (「移到废纸篓」/「已损坏」):**\n"
    "Move `Memo.app` to `/Applications`, then clear the browser quarantine attribute once in Terminal:\n"
    "```sh\n"
    "xattr -cr /Applications/Memo.app\n"
    "```\n"
    "*(If the alert says \"Apple could not verify\", you can alternatively click **Done** → **System Settings → Privacy & Security** → **Open Anyway**. Future in-app updates clear quarantine automatically.)*\n"
)
with open(os.path.join(stage_dir, "release-notes.md"), "w", encoding="utf-8") as f:
    f.write(release_notes)
PY

TITLE="Memo v${SHORT_VERSION} (build ${BUILD_NUMBER})"
echo "==> Publishing GitHub Release $RELEASE_TAG..."
if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
  gh release upload "$RELEASE_TAG" \
    "$stage/$ASSET_NAME" \
    "$stage/update-manifest.json" \
    --clobber
  gh release edit "$RELEASE_TAG" \
    --title "$TITLE" \
    --notes-file "$stage/release-notes.md" \
    --latest
else
  gh release create "$RELEASE_TAG" \
    "$stage/$ASSET_NAME" \
    "$stage/update-manifest.json" \
    --target "$HEAD_SHA" \
    --title "$TITLE" \
    --notes-file "$stage/release-notes.md" \
    --latest
fi

if [[ "$install_local" -eq 1 ]]; then
  echo "==> Updating $HOME/Applications/Memo.app..."
  pkill -TERM -f "$HOME/Applications/Memo.app/Contents/MacOS/Memo" || true
  sleep 1
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Memo.app"
  ditto "$stage/Memo.app" "$HOME/Applications/Memo.app"
  open "$HOME/Applications/Memo.app"
fi

echo ""
echo "Shipped Memo v${SHORT_VERSION} (build ${BUILD_NUMBER}) [$COMMIT_SHA]"
echo "Release: https://github.com/MDisdog/Memo/releases/tag/${RELEASE_TAG}"
