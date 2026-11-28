#!/bin/bash
# Linux-side switching between the Linux desktop and Android. Runs INSIDE Debian as root.
# Env: LINUX_USER. Safe to re-run. Called from provision.sh.
#
# Installs:
#   /usr/local/bin/dockstation               "dockstation android" / "dockstation linux"
#   "Android" menu entry + dock button       (added at login by dockstation-session-setup)
#   Ctrl+Alt+A                               switch the monitor to Android
set -euo pipefail
LINUX_USER=${LINUX_USER:?}
HOME_DIR=$(getent passwd "$LINUX_USER" | cut -d: -f6)

cat > /usr/local/bin/dockstation <<'SH'
#!/bin/sh
# Ask dockstationd (in Termux) to switch what the monitor shows.
#   dockstation android   Android's desktop (Linux keeps running behind it)
#   dockstation linux     back to this Linux desktop
case "$1" in android|linux) ;; *) echo "usage: dockstation android|linux" >&2; exit 2 ;; esac
FIFO=/tmp/dockstation.cmd                      # shared with Termux ($PREFIX/tmp)
[ -p "$FIFO" ] || { echo "dockstation: dockstationd is not running in Termux" >&2; exit 1; }
timeout 2 sh -c 'echo "$1" > "$2"' sh "$1" "$FIFO"
SH
chmod 755 /usr/local/bin/dockstation

cat > /usr/share/applications/dockstation-android.desktop <<'INI'
[Desktop Entry]
Type=Application
Name=Android
Comment=Show Android on this screen (Ctrl+Alt+A). Linux keeps running.
Exec=dockstation android
Icon=phone
Categories=System;
INI

cat > /usr/local/bin/dockstation-session-setup <<'SH'
#!/bin/bash
# Runs at XFCE login (autostart). Idempotent: adds the Ctrl+Alt+A shortcut and an "Android"
# launcher at the end of the dock (panel-2) if they are missing.
q() { xfconf-query "$@"; }
q -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary><Alt>a' -n -t string -s 'dockstation android'

PANEL_DIR="$HOME/.config/xfce4/panel"
if ! ls "$PANEL_DIR"/launcher-*/dockstation-android.desktop > /dev/null 2>&1; then
  last=$(q -c xfce4-panel -l | sed -n 's|^/plugins/plugin-\([0-9]*\)$|\1|p' | sort -n | tail -1)
  id=$(( ${last:-0} + 1 ))
  q -c xfce4-panel -p "/plugins/plugin-$id" -n -t string -s launcher
  mkdir -p "$PANEL_DIR/launcher-$id"
  cp /usr/share/applications/dockstation-android.desktop "$PANEL_DIR/launcher-$id/"
  q -c xfce4-panel -p "/plugins/plugin-$id/items" -n -a -t string -s dockstation-android.desktop
  ids=$(q -c xfce4-panel -p /panels/panel-2/plugin-ids | grep -E '^[0-9]+$')
  args=()
  for i in $ids $id; do args+=(-t int -s "$i"); done
  q -c xfce4-panel -p /panels/panel-2/plugin-ids -n -a "${args[@]}"
  xfce4-panel -r
fi
SH
chmod 755 /usr/local/bin/dockstation-session-setup

mkdir -p "$HOME_DIR/.config/autostart"
cat > "$HOME_DIR/.config/autostart/dockstation-session-setup.desktop" <<'INI'
[Desktop Entry]
Type=Application
Name=Dockstation session setup
Exec=/usr/local/bin/dockstation-session-setup
NoDisplay=true
INI
chown -R "$LINUX_USER:$LINUX_USER" "$HOME_DIR/.config"
echo "== dockstation switching installed"
