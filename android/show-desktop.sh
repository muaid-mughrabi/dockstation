#!/usr/bin/env bash
# Open the Termux:X11 view fullscreen on the external monitor (from the Mac, over adb).
# The external display's id can change between connections, so look it up each time.
set -euo pipefail
cd "$(dirname "$0")"
SERIAL=$(./connect.sh)
s() { adb -s "$SERIAL" shell "$@"; }

DISPLAY_ID=$(s cmd display get-displays | awk '/type EXTERNAL/ { match($0, /displayId [0-9]+/); print substr($0, RSTART+10, RLENGTH-10); exit }')
[[ -n "$DISPLAY_ID" ]] || { echo "No external display connected." >&2; exit 1; }

# Restart the viewer app: if the X server was restarted behind its back, it keeps showing the
# last frame (only the pointer still moves) until it reconnects. The X server and desktop run
# in Termux, so this does not affect open windows.
s am force-stop com.termux.x11
s am start -n com.termux.x11/.MainActivity --display "$DISPLAY_ID" --windowingMode 1 >/dev/null
echo "Termux:X11 shown on display $DISPLAY_ID"
