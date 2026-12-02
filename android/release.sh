#!/usr/bin/env bash
# Publish a Dockstation release on GitHub: what phones update to (termux/update.py, the
# "Update Dockstation to <version>" bar on the app's Touchpad screen).
#
#   android/release.sh [--dry-run]
#
# The version is the app's versionName (app/AndroidManifest.xml; raise versionCode with it). Three
# files, each listed by GitHub with its SHA-256, which the phone checks:
#   dockstation-<version>.tar.gz   ~/dockstation in Termux (android/lib.sh dock_stage, as "push")
#   dockstation-<version>.apk      the app, built on the phone with the release key
#                                  (~/.dockstation/app-signing.jks in Termux: updates need the same key)
#   dockstation-cast-sender        debian/cast/build.sh's output; refused if older than its patch
# Needs: a clean, pushed main branch; the phone (app build tools, step 7 of AGENTS.md); gh.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
DRY=${1:-}
VERSION=$(dock_version)
TAG="v$VERSION.0"
ROOT=$(cd .. && pwd)

[[ -z $(git -C "$ROOT" status --porcelain) ]] || { echo "Commit first (the release is built from HEAD)." >&2; exit 1; }
git -C "$ROOT" fetch -q origin
[[ $(git -C "$ROOT" rev-parse HEAD) == $(git -C "$ROOT" rev-parse origin/main) ]] || { echo "Push first: HEAD is not origin/main." >&2; exit 1; }
if gh release view "$TAG" > /dev/null 2>&1; then echo "$TAG exists: raise the version in app/AndroidManifest.xml." >&2; exit 1; fi

SENDER="$ROOT/debian/cast/out/dockstation-cast-sender"
want=$({ sed -n 's/^OPENSCREEN=//p' "$ROOT/debian/cast/build.sh"; cat "$ROOT/debian/cast/openscreen-live.patch"; } | shasum -a 256 | cut -d' ' -f1)
[[ -f $SENDER && $(cat "$SENDER.source" 2>/dev/null) == "$want" ]] ||
  { echo "The cast sender is missing or older than its patch: debian/cast/build.sh" >&2; exit 1; }

out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
echo "== bundle"
dock_stage "$out/stage"
(cd "$out/stage" && COPYFILE_DISABLE=1 tar -czf "$out/dockstation-$VERSION.tar.gz" dockstation)

echo "== app (built on the phone)"
dock_ssh_target
./termux.sh push > /dev/null
./termux.sh 'cd ~/dockstation/app && ./build.sh 2>&1 | grep -vE "^Note:" | tail -1'
scp "${DOCK_SCP_OPTS[@]}" "$DOCK_SSH_HOST":dockstation/app/build/dockstation.apk "$out/dockstation-$VERSION.apk"
cp "$SENDER" "$out/dockstation-cast-sender"

ls -l "$out"/dockstation-*
if [[ $DRY == --dry-run ]]; then echo "dry run: not published"; exit 0; fi
gh release create "$TAG" --title "Dockstation $VERSION" --target main \
  --notes "Phones with Dockstation 0.20 or newer show **Update Dockstation to $VERSION** at the top of the Touchpad screen (long-press Dockstation → Touchpad). Otherwise: \`git pull\`, \`android/termux.sh push\` and \`android/install-app.sh\` (see AGENTS.md)." \
  "$out/dockstation-$VERSION.tar.gz" "$out/dockstation-$VERSION.apk" "$out/dockstation-cast-sender"
