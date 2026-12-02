#!/usr/bin/env bash
# Install the Dockstation app and (re)grant what it needs.
#
#   android/install-app.sh           download the latest GitHub release (checksum-verified)
#   android/install-app.sh --build   build it on the phone from app/ instead (needs the build
#                                    tools: pkg install aapt2 d8 apksigner zipalign zip unzip
#                                    openjdk-21 curl)
#
# Android may drop the app's accessibility service while updating it, so this re-applies the
# settings every time. Android only accepts an update signed like the installed app: switching
# between release and self-built APKs needs an uninstall first (adb uninstall app.dockstation).
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
SERIAL=$(dock_serial)
s() { adb -s "$SERIAL" shell "$@"; }
REPO=muaid-mughrabi/dockstation
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

if [[ ${1:-} == --build ]]; then
  dock_ssh_target
  ./termux.sh push > /dev/null
  ./termux.sh 'cd ~/dockstation/app && ./build.sh 2>&1 | grep -vE "^Note:" | tail -1'
  scp "${DOCK_SCP_OPTS[@]}" "$DOCK_SSH_HOST":dockstation/app/build/dockstation.apk "$tmp/dockstation.apk"
else
  curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" -o "$tmp/release.json"
  read -r tag url digest < <(python3 -I - "$tmp/release.json" <<'PY'
import json, sys
rel = json.load(open(sys.argv[1]))
a = next(a for a in rel["assets"] if a["name"].startswith("dockstation") and a["name"].endswith(".apk")
         and not a["name"].startswith("dockstation-tv"))
print(rel["tag_name"], a["browser_download_url"], (a.get("digest") or "").removeprefix("sha256:"))
PY
)
  curl -fL -o "$tmp/dockstation.apk" "$url"
  got=$( (sha256sum "$tmp/dockstation.apk" 2>/dev/null || shasum -a 256 "$tmp/dockstation.apk") | awk '{print $1}')
  [[ -z $digest || $got == "$digest" ]] || { echo "Checksum mismatch for $url" >&2; exit 1; }
  echo "Downloaded Dockstation $tag (sha256 $got)"
fi

if ! adb -s "$SERIAL" install -r "$tmp/dockstation.apk"; then
  echo "Install failed. If it says UPDATE_INCOMPATIBLE, the installed app was signed with a" \
       "different key: uninstall it first (adb uninstall app.dockstation)." >&2
  exit 1
fi
s appops set app.dockstation SYSTEM_ALERT_WINDOW allow
# Lets the app install its own updates (Android still asks "Update this app?" each time).
s appops set app.dockstation REQUEST_INSTALL_PACKAGES allow
# Lets the app put its accessibility service back after a force stop (battery cleaners).
s pm grant app.dockstation android.permission.WRITE_SECURE_SETTINGS
s am start -n app.dockstation/.LinuxActivity > /dev/null   # leave Android's "stopped" state
./settings.sh apply | grep -E 'accessibility|battery'
sleep 3
s am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND --es cmd status \
  | grep -oE 'data="[^"]*"'
