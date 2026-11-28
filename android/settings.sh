#!/usr/bin/env bash
# Show, apply or revert the Android settings the pocket desktop relies on.
#
#   android/settings.sh status   show current values
#   android/settings.sh apply    set the values the desktop needs
#   android/settings.sh revert   restore the values the phone had before this project
set -euo pipefail
cd "$(dirname "$0")"
SERIAL=$(./connect.sh)
s() { adb -s "$SERIAL" shell "$@"; }

# namespace key  desired  baseline(value found on 2026-11-28 before any change)
SETTINGS=(
  "global force_desktop_mode_on_external_displays 1 1"   # monitor is its own desktop, not a mirror
  "global enable_freeform_support                1 1"   # windows on the external display
  "global stay_on_while_plugged_in              15 0"   # don't sleep while charging (phone sleeping = monitor goes black)
)

case "${1:-status}" in
  status)
    for row in "${SETTINGS[@]}"; do read -r ns key want base <<<"$row"
      printf '%-45s now=%-5s desired=%-3s baseline=%s\n' "$ns/$key" "$(s settings get "$ns" "$key")" "$want" "$base"; done ;;
  apply|revert)
    for row in "${SETTINGS[@]}"; do read -r ns key want base <<<"$row"
      val=$([[ $1 == apply ]] && echo "$want" || echo "$base")
      s settings put "$ns" "$key" "$val"; echo "$ns/$key = $val"; done
    echo "Desktop-mode changes take effect after a reboot (adb reboot)." ;;
  *) echo "usage: $0 status|apply|revert" >&2; exit 2 ;;
esac
