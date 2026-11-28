#!/usr/bin/env bash
# Install the Termux:X11 app (shows the Linux desktop) from its official GitHub release,
# verifying the download against the checksum GitHub publishes.
#
#   android/install-termux-x11.sh
#
# Uses the plain "universal" APK, not the "sharedUid" one (that only works with Termux builds
# signed with the same key).
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
SERIAL=$(dock_serial)
ASSET=termux-x11-universal-release.apk
API=https://api.github.com/repos/termux/termux-x11/releases/tags/nightly

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
curl -fsSL "$API" -o "$tmp/release.json"
read -r url digest < <(python3 -I - "$tmp/release.json" "$ASSET" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1]))
a = next(a for a in rel["assets"] if a["name"] == sys.argv[2])
print(a["browser_download_url"], (a.get("digest") or "").removeprefix("sha256:"))
PY
)
curl -fL -o "$tmp/$ASSET" "$url"
if [[ -n $digest ]]; then
  got=$( (sha256sum "$tmp/$ASSET" 2>/dev/null || shasum -a 256 "$tmp/$ASSET") | awk '{print $1}')
  [[ $got == "$digest" ]] || { echo "Checksum mismatch for $ASSET" >&2; exit 1; }
  echo "Checksum OK ($digest)"
else
  echo "Warning: GitHub published no checksum for $ASSET; not verified." >&2
fi
adb -s "$SERIAL" install -r "$tmp/$ASSET"
adb -s "$SERIAL" shell pm grant com.termux.x11 android.permission.POST_NOTIFICATIONS || true
