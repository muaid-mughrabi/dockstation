#!/data/data/com.termux/files/usr/bin/bash
# Run a command inside the running XFCE session (as the desktop user, with its DISPLAY and
# D-Bus), e.g. to change settings with xfconf-query. Runs inside Termux.
#
#   in-session.sh 'xfconf-query -c xfwm4 -p /general/use_compositing'
set -euo pipefail
STATE="$HOME/.pocket-desktop"
LINUX_USER=$(cat "$STATE/linux-user" 2>/dev/null || echo user)

pid=$(pgrep -x xfce4-session | head -1) || { echo "XFCE is not running" >&2; exit 1; }
bus=$(tr '\0' '\n' < "/proc/$pid/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')

proot-distro login --isolated --shared-tmp --user "$LINUX_USER" \
  -e DISPLAY=:0 -e DBUS_SESSION_BUS_ADDRESS="$bus" -e PULSE_SERVER=tcp:127.0.0.1 \
  -e NO_AT_BRIDGE=1 -e LIBGL_DRI3_DISABLE=1 \
  debian -- bash -lc "$*"
# Not "2> >(grep -v 'proot warning')": proot waits for that filter and the filter waits for
# proot, so the command never returns.
