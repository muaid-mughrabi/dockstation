#!/bin/bash
# Linux-side switching between the Linux desktop and Android. Runs INSIDE Debian as root.
# Env: LINUX_USER. Safe to re-run. Called from provision.sh.
#
# Installs:
#   /usr/local/bin/dockstation               "dockstation android" / "dockstation linux"
#   /usr/local/bin/dockstation-input         keyboard/mouse receiver (started by desktop.sh)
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

# Input receiver: while the phone has Android's focus, the Dockstation app forwards the external
# keyboard and mouse here and they are injected into X (XTest); so does the TV stream relay
# (termux/stream.py) for the TV's keyboard and mouse. Local only, token-protected.
export DEBIAN_FRONTEND=noninteractive
apt-get install -y --no-install-recommends python3 python3-xlib >/dev/null
# Sound: panel icon to pick the output (Android output / Phone speaker) and volume; full mixer.
apt-get install -y --no-install-recommends xfce4-pulseaudio-plugin pavucontrol >/dev/null
# playerctl: dockstationd pauses media players (Brave, video players) when the monitor is unplugged.
apt-get install -y --no-install-recommends playerctl >/dev/null
cat > /usr/local/bin/dockstation-input <<'PY'
#!/usr/bin/env python3
"""Inject keyboard/mouse events from the Dockstation app into the X display.

Listens on 127.0.0.1:47811. First line: "auth <token>" (DOCKSTATION_TOKEN). Then one event per line:
  m <dx> <dy>          relative pointer motion
  a <x> <y>            absolute pointer position (screen pixels)
  b <button> <1|0>     X button press/release (1 left, 2 middle, 3 right, 4/5 wheel, 6/7 h-wheel, 8/9)
  k <keycode> <1|0>    X keycode press/release (Linux evdev scancode + 8)
"""
import hmac, os, socketserver, sys, threading
from Xlib import X, display
from Xlib.ext import xtest

TOKEN = os.environ["DOCKSTATION_TOKEN"]
PORT = int(os.environ.get("DOCKSTATION_INPUT_PORT", "47811"))
dpy = display.Display()
lock = threading.Lock()


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        first = self.rfile.readline().decode(errors="replace").strip()
        if not hmac.compare_digest(first, "auth " + TOKEN):
            return
        for raw in self.rfile:
            p = raw.decode(errors="replace").split()
            try:
                with lock:
                    if p[0] == "m":
                        xtest.fake_input(dpy, X.MotionNotify, detail=1, x=int(p[1]), y=int(p[2]))
                    elif p[0] == "a":
                        xtest.fake_input(dpy, X.MotionNotify, detail=0, x=int(p[1]), y=int(p[2]))
                    elif p[0] == "b":
                        xtest.fake_input(dpy, X.ButtonPress if p[2] == "1" else X.ButtonRelease, int(p[1]))
                    elif p[0] == "k":
                        xtest.fake_input(dpy, X.KeyPress if p[2] == "1" else X.KeyRelease, int(p[1]))
                    dpy.flush()
            except (IndexError, ValueError) as e:
                print("bad event", raw, e, file=sys.stderr)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


Server(("127.0.0.1", PORT), Handler).serve_forever()
PY
chmod 755 /usr/local/bin/dockstation-input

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
# Sound icon in the top panel (panel-1), left of the clock, if there is none yet.
if ! q -c xfce4-panel -l -v | grep -qE '^/plugins/plugin-[0-9]+ +pulseaudio$'; then
  last=$(q -c xfce4-panel -l | sed -n 's|^/plugins/plugin-\([0-9]*\)$|\1|p' | sort -n | tail -1)
  id=$(( ${last:-0} + 1 ))
  q -c xfce4-panel -p "/plugins/plugin-$id" -n -t string -s pulseaudio
  ids=$(q -c xfce4-panel -p /panels/panel-1/plugin-ids | grep -E '^[0-9]+$')
  clock=$(q -c xfce4-panel -l -v | sed -nE 's|^/plugins/plugin-([0-9]+) +clock$|\1|p' | head -1)
  args=()
  for i in $ids; do
    [[ $i == "$clock" ]] && args+=(-t int -s "$id")
    args+=(-t int -s "$i")
  done
  [[ -n $clock ]] || args+=(-t int -s "$id")
  q -c xfce4-panel -p /panels/panel-1/plugin-ids -n -a "${args[@]}"
  restart_panel=1
fi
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
  restart_panel=1
fi
[[ -z ${restart_panel:-} ]] || xfce4-panel -r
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
