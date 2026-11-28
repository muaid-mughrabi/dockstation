#!/usr/bin/env bash
# Build the Dockstation app on the phone (in Termux), install it, and (re)grant what it needs.
# Android may drop the app's accessibility service while updating it, so this re-applies it.
#
#   android/install-app.sh
set -euo pipefail
cd "$(dirname "$0")"
SERIAL=$(./connect.sh)
s() { adb -s "$SERIAL" shell "$@"; }

./termux.sh push > /dev/null
./termux.sh 'cd ~/dockstation/app && ./build.sh 2>&1 | grep -vE "^Note:" | tail -1'
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
HOST=${SERIAL%:*}
scp -q -o "ControlPath=$HOME/.ssh/cm-dockstation-%C" -i "${DOCKSTATION_SSH_KEY:-$HOME/.ssh/dockstation_ed25519}" \
  -P 8022 "$HOST":dockstation/app/build/dockstation.apk "$tmp/"
adb -s "$SERIAL" install -r "$tmp/dockstation.apk"
s appops set app.dockstation SYSTEM_ALERT_WINDOW allow
s am start -n app.dockstation/.LinuxActivity > /dev/null   # leave Android's "stopped" state
./settings.sh apply | grep -E 'accessibility|battery'
sleep 3
s am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND --es cmd status \
  | grep -oE 'data="[^"]*"'
