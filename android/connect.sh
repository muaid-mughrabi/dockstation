#!/usr/bin/env bash
# Find the phone and print its adb serial, connecting over Wi-Fi if needed.
#
#   android/connect.sh      -> prints the adb serial (USB serial or ip:port)
#
# Order: $DOCKSTATION_SERIAL; the one phone adb already sees (USB or Wi-Fi); adb's own mDNS
# discovery of a paired phone with Wireless debugging on; macOS dns-sd as a fallback.
# The wireless-debugging port changes each time it is toggled, so it is discovered, not stored.
set -euo pipefail
SERVICE="_adb-tls-connect._tcp"

if [[ -n ${DOCKSTATION_SERIAL:-} ]]; then echo "$DOCKSTATION_SERIAL"; exit 0; fi

# TVs (e.g. one set up with install-tv.sh) are not the phone.
not_tv() { while read -r s; do
  [[ $(adb -s "$s" shell getprop ro.build.characteristics 2>/dev/null < /dev/null) == *tv* ]] || echo "$s"
done; }

# Already connected? Reuse it (prefer a single device; mDNS duplicates of it are skipped).
devices=$(adb devices | awk 'NR>1 && $2=="device" && $1 !~ /_adb-tls-connect/ {print $1}' | not_tv)
count=$(printf '%s' "$devices" | grep -c . || true)
if [[ $count == 1 ]]; then echo "$devices"; exit 0; fi
if (( count > 1 )); then
  echo "Several phones connected ($(echo $devices)); set DOCKSTATION_SERIAL to choose one." >&2; exit 1
fi
# adb may already have auto-connected over Wi-Fi under the phone's mDNS name (possibly listed
# twice): use it. (SSH then goes through an adb tunnel, see lib.sh.)
mdns=$(adb devices | awk 'NR>1 && $2=="device" && $1 ~ /_adb-tls-connect/ {print $1}' | not_tv | head -1)
if [[ -n $mdns ]]; then echo "$mdns"; exit 0; fi

# Candidates: adb's own discovery (Linux, macOS, Windows) — its cache can hold stale ports, so
# every candidate is tried — then macOS dns-sd (adb's mDNS backend is sometimes disabled there).
candidates=$(adb mdns services 2>/dev/null | awk -v s="$SERVICE" '$0 ~ s {print $NF}')
if command -v dns-sd > /dev/null; then
  run_for() { local secs=$1; shift; "$@" & local pid=$!; sleep "$secs"; kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; }
  for instance in $(run_for 4 dns-sd -B "$SERVICE" local. 2>/dev/null | awk '/Add/ {print $NF}' | sort -u); do
    hostport=$(run_for 3 dns-sd -L "$instance" "$SERVICE" local. 2>/dev/null | awk '/can be reached at/ {print $(NF-2); exit}')
    [[ -n $hostport ]] || continue
    host=${hostport%:*}; host=${host%.}; port=${hostport##*:}
    ip=$(dscacheutil -q host -a name "$host" 2>/dev/null | awk '/ip_address/ {print $2; exit}')
    candidates="$candidates ${ip:-$host}:$port"
  done
fi

target=""
for c in $candidates; do
  adb connect "$c" > /dev/null 2>&1 || true
  if [[ $(adb -s "$c" get-state 2>/dev/null) == device && -n $(echo "$c" | not_tv) ]]; then
    target=$c; break
  fi
  adb disconnect "$c" > /dev/null 2>&1 || true
done

[[ -n $target ]] || {
  echo "No phone found. Connect it by USB with USB debugging on, or turn on Wireless debugging" \
       "(same Wi-Fi) and pair once with: adb pair <ip>:<pairing-port>" >&2
  exit 1
}
echo "$target"
