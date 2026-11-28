#!/usr/bin/env bash
# Find the phone's wireless-debugging endpoint on the local network and connect adb to it.
# The port changes every time wireless debugging is toggled, so we discover it via mDNS
# (macOS dns-sd) instead of hard-coding it. The Mac must already be paired with the phone.
#
# Usage: android/connect.sh        -> prints the adb serial (ip:port) on success
set -euo pipefail

SERVICE="_adb-tls-connect._tcp"

# Run a command for N seconds, then stop it (dns-sd browses forever).
run_for() { local secs=$1; shift; "$@" & local pid=$!; sleep "$secs"; kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; }

# Already connected? Reuse it.
existing=$(adb devices | awk 'NR>1 && $2=="device" && $1 ~ /:[0-9]+$/ {print $1; exit}')
if [[ -n "${existing}" ]]; then echo "${existing}"; exit 0; fi

instance=$(run_for 4 dns-sd -B "$SERVICE" local. 2>/dev/null | awk '/Add/ {print $NF; exit}')
[[ -n "${instance}" ]] || { echo "No phone found. Is Wireless debugging on and the phone on the same Wi-Fi?" >&2; exit 1; }

target=$(run_for 3 dns-sd -L "$instance" "$SERVICE" local. 2>/dev/null | awk '/can be reached at/ {print $(NF-2); exit}')
host=${target%:*}; port=${target##*:}
host=${host%.}
ip=$(dscacheutil -q host -a name "$host" | awk '/ip_address/ {print $2; exit}')

adb connect "${ip:-$host}:${port}" >&2
echo "${ip:-$host}:${port}"
