#!/usr/bin/env bash
# Show, apply or revert the Android settings the Dockstation relies on.
#
#   android/settings.sh status   show current values
#   android/settings.sh apply    set the values the desktop needs (the first time, after saving
#                                the phone's own values on the phone)
#   android/settings.sh revert   restore the values the phone had before this project
set -euo pipefail
cd "$(dirname "$0")"
SERIAL=$(./connect.sh)
s() { adb -s "$SERIAL" shell "$@"; }

# namespace key  desired  baseline(value found on 2026-11-28 before any change; null = unset)
# The baseline is the value on the phone this list was written on; revert uses it only for a
# setting the phone's own saved values (BEFORE, below) lack.
SETTINGS=(
  "global force_desktop_mode_on_external_displays 1 1"      # monitor is its own desktop, not a mirror
  # Floating (freeform) windows OFF: with them on, Android puts an invisible caption bar over the
  # top of the monitor even on fullscreen apps; one click there (e.g. while the mouse is not
  # captured) turns the Linux view into a small centred floating window, and X shrinks with it.
  # Trade-off: Android apps on the monitor open fullscreen. Linux has its own windows anyway.
  "global enable_freeform_support                0 1"
  "global stay_on_while_plugged_in              15 0"      # don't sleep while charging (phone sleeping = monitor goes black)
  "global settings_enable_monitor_phantom_procs false null" # = Developer options > "Disable child process restrictions"
  # = Developer options > "Suspend execution for cached apps" off. ZTE's freezer used it to freeze
  # Termux (foreground service and all): X, XFCE, sshd and dockstationd stopped mid-use.
  "global cached_apps_freezer disabled device_default"
  # Termux:X11's KeyInterceptor: while Linux is in front, Alt+Tab, Super, Ctrl+Space etc. go to
  # Linux instead of Android. Dockstation's InputRouterService: external keyboard and mouse go to
  # Linux while the phone has focus. (Overwrites the list of enabled accessibility services; there
  # were none before this project.)
  "secure enabled_accessibility_services com.termux.x11/com.termux.x11.utils.KeyInterceptor:app.dockstation/app.dockstation.InputRouterService null"
  "secure accessibility_enabled 1 0"
  # Lets apps reach Android functions outside the public SDK by reflection (permission checks
  # still apply). Dockstation needs two of them to watch the mouse without taking it
  # (AccessibilityServiceInfo#setObservedMotionEventSources, InputEvent#getDisplayId).
  "global hidden_api_policy 1 null"
)
# Battery: "Unrestricted" + allowed to run in the background (not enough on its own on ZTE).
APPS=(com.termux com.termux.x11 app.dockstation)
# Android 12+ kills an app's child processes beyond 32 ("phantom process killer"): with XFCE,
# Brave and helpers running, Termux loses the X server, desktop and sshd ("signal 9").
PHANTOM_MAX=2147483647

put() { if [[ $3 == null ]]; then s settings delete "$1" "$2" >/dev/null; else s settings put "$1" "$2" "$3"; fi; }

# The phone's own values from before the first apply, one "<namespace>/<key> <value>" a line, kept
# on the phone so any computer can revert them. Another phone's values differ from the baseline
# column: one had stay_on_while_plugged_in=7 and no desktop-mode or freeform setting at all.
# The path only ever inside a command string: Git Bash turns an argument starting with "/" into
# a Windows path before adb sees it.
BEFORE=/data/local/tmp/dockstation-settings-before
before() {   # namespace key -> the saved value; fails when none was saved
  s "cat $BEFORE 2>/dev/null" | tr -d '\r' |
    awk -v k="$1/$2" '$1 == k { sub(/^[^ ]+ /, ""); print; f = 1 } END { exit !f }'
}
save_before() {   # once: a later apply would save values this project already set
  [[ $(s "[ -f $BEFORE ] && echo saved" | tr -d '\r') == saved ]] && return
  local lines=() row ns key
  for row in "${SETTINGS[@]}"; do read -r ns key _ <<<"$row"
    lines+=("$ns/$key $(s settings get "$ns" "$key" | tr -d '\r')"); done
  s "cat > $BEFORE" < <(printf '%s\n' "${lines[@]}")
  echo "saved the phone's own values in $BEFORE (for revert)"
}

case "${1:-status}" in
  status)
    for row in "${SETTINGS[@]}"; do read -r ns key want base <<<"$row"
      if saved=$(before "$ns" "$key"); then base=$saved; else base="$base (list)"; fi
      printf '%-50s now=%-6s desired=%-6s before=%s\n' "$ns/$key" "$(s settings get "$ns" "$key")" "$want" "$base"; done
    printf '%-50s now=%-6s desired=%s\n' "device_config activity_manager/max_phantom_processes" \
      "$(s device_config get activity_manager max_phantom_processes)" "$PHANTOM_MAX"
    # Android 12 has no get_sync_disabled_for_tests (it prints "Invalid command").
    sync=$(s device_config get_sync_disabled_for_tests 2>/dev/null | grep -v '^Invalid command' || true)
    printf '%-50s now=%s\n' "device_config sync (persistent = not reset by Google)" "${sync:-unknown}"
    printf '%-50s %s\n' "battery unrestricted" "$(s dumpsys deviceidle whitelist | grep -oE "$(IFS='|'; echo "${APPS[*]}")" | tr '\n' ' ')" ;;
  apply|revert)
    [[ $1 == apply ]] && save_before
    for row in "${SETTINGS[@]}"; do read -r ns key want base <<<"$row"
      if [[ $1 == apply ]]; then val=$want; elif ! val=$(before "$ns" "$key"); then val=$base; fi
      put "$ns" "$key" "$val"; echo "$ns/$key = $val"; done
    # The next apply saves them again, from the phone as it is then.
    [[ $1 == revert ]] && s "rm -f $BEFORE"
    for a in "${APPS[@]}"; do
      if [[ $1 == apply ]]; then
        s dumpsys deviceidle whitelist +"$a" > /dev/null
        s cmd appops set "$a" RUN_ANY_IN_BACKGROUND allow; s cmd appops set "$a" RUN_IN_BACKGROUND allow
      else
        s dumpsys deviceidle whitelist -"$a" > /dev/null
        s cmd appops set "$a" RUN_ANY_IN_BACKGROUND default; s cmd appops set "$a" RUN_IN_BACKGROUND default
      fi
    done
    echo "battery: ${APPS[*]} $([[ $1 == apply ]] && echo unrestricted || echo optimised)"
    if [[ $1 == apply ]]; then
      s device_config set_sync_disabled_for_tests persistent
      s device_config put activity_manager max_phantom_processes "$PHANTOM_MAX"
    else
      s device_config delete activity_manager max_phantom_processes || true
      s device_config set_sync_disabled_for_tests none
    fi
    echo "device_config activity_manager/max_phantom_processes = $(s device_config get activity_manager max_phantom_processes)"
    echo "Desktop-mode changes take effect after a reboot (adb reboot)." ;;
  *) echo "usage: $0 status|apply|revert" >&2; exit 2 ;;
esac
