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
# Ask dockstationd (in Termux) to switch what the monitor shows, or to play a video.
#   dockstation android               Android's desktop (Linux keeps running behind it)
#   dockstation linux                 back to this Linux desktop
#   dockstation play <url> [seconds]  play a web video (YouTube etc.) in mpv with the phone's
#                                     hardware video decoder, optionally from a position
#   dockstation touchmode             Linux on the phone screen: switch between touch (tap where
#                                     you mean) and a pointer steered like a touchpad
FIFO=/tmp/dockstation.cmd                      # shared with Termux ($PREFIX/tmp)
case "$1" in
  android|linux|touchmode) line=$1 ;;
  play)
    case "$2" in http://*|https://*) ;; *) echo "dockstation play: needs an http(s) address" >&2; exit 2 ;; esac
    case "$2" in *[[:space:]]*) echo "dockstation play: address contains spaces" >&2; exit 2 ;; esac
    start=$(printf '%s' "${3:-0}" | tr -cd '0-9.')
    line="play $2 ${start:-0}" ;;
  *) echo "usage: dockstation android|linux|touchmode|play <url> [seconds]" >&2; exit 2 ;;
esac
[ -p "$FIFO" ] || { echo "dockstation: dockstationd is not running in Termux" >&2; exit 1; }
timeout 2 sh -c 'echo "$1" > "$2"' sh "$line" "$FIFO"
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
# xprintidle: dockstationd stops an unused desktop (no monitor, no input for a while).
apt-get install -y --no-install-recommends playerctl xprintidle >/dev/null
# "Play in video player" (Ctrl+Alt+P): reads the browser tab's address, hands it to mpv on the
# Termux side (hardware decoding, smooth 1080p60; the browser in proot manages ~16 fps on YouTube).
apt-get install -y --no-install-recommends xdotool xclip x11-utils libnotify-bin >/dev/null
# Wallpaper: XFCE's default picture is an SVG, which xfdesktop draws again from scratch, on the
# CPU, each time the screen changes size (rotating, Android's keyboard, a monitor): ~2 s on a
# phone, with the new area black meanwhile. The same picture as a PNG only needs scaling (~0.4 s).
# dockstation-session-setup puts it where the default is still in use.
apt-get install -y --no-install-recommends librsvg2-bin >/dev/null
if [[ -f /usr/share/backgrounds/xfce/xfce-x.svg ]]; then
  mkdir -p /usr/local/share/backgrounds
  rsvg-convert -w 2400 -h 1350 /usr/share/backgrounds/xfce/xfce-x.svg \
    -o /usr/local/share/backgrounds/dockstation-xfce-x.png
fi
cat > /usr/local/bin/dockstation-play-tab <<'SH'
#!/bin/bash
# Play the video of the browser tab in front in mpv (via dockstationd), from the same position,
# and pause it in the browser. Bound to Ctrl+Alt+P and the "Play in video player" menu entry.
set -u
win=$(xdotool getactivewindow 2>/dev/null) || exit 0
class=$(xprop -id "$win" WM_CLASS 2>/dev/null | tr 'A-Z' 'a-z')
case "$class" in *brave*|*chrom*|*firefox*|*epiphany*|*falkon*) ;;
  *) notify-send -i dialog-information "Video player: no browser in front" \
       "Bring the browser tab with the video to the front, then press Ctrl+Alt+P."; exit 0 ;;
esac
case "$class" in
  *crx_*) notify-send -i dialog-information "Video player: app window" \
            "Installed web apps (e.g. YouTube) have no address bar. Use ⋮ › Open in Brave, then press Ctrl+Alt+P in the tab."
          exit 0 ;;
esac
saved=$(xclip -o -selection clipboard 2>/dev/null)
printf '' | xclip -selection clipboard
xdotool key --clearmodifiers ctrl+l; sleep 0.15
xdotool key --clearmodifiers ctrl+c; sleep 0.25
xdotool key --clearmodifiers Escape
url=$(xclip -o -selection clipboard 2>/dev/null)
printf '%s' "$saved" | xclip -selection clipboard   # give the clipboard back
case "$url" in
  http://*|https://*) ;;
  *) notify-send -i dialog-warning "Video player: no address" "Could not read the tab's address. Click into the page and try again."; exit 0 ;;
esac
player=$(playerctl -l 2>/dev/null | grep -iE 'brave|chrom|firefox|epiphany|falkon' | head -1)
pos=0
if [ -n "$player" ]; then
  pos=$(playerctl -p "$player" position 2>/dev/null | cut -d. -f1)
  playerctl -p "$player" pause 2>/dev/null
fi
notify-send -i video-x-generic "Opening in the video player" "$url"
dockstation play "$url" "${pos:-0}"
SH
chmod 755 /usr/local/bin/dockstation-play-tab
cat > /usr/share/applications/dockstation-play.desktop <<'INI'
[Desktop Entry]
Type=Application
Name=Play in video player
Comment=Play the browser tab's video (YouTube etc.) smoothly with the phone's video decoder (Ctrl+Alt+P)
Exec=dockstation-play-tab
Icon=video-x-generic
Categories=AudioVideo;Video;
INI
cat > /usr/local/bin/dockstation-input <<'PY'
#!/usr/bin/env python3
"""Inject keyboard/mouse events from the Dockstation app into the X display.

Listens on 127.0.0.1:47811. First line: "auth <token>" (DOCKSTATION_TOKEN). Then one event per line:
  m <dx> <dy>          relative pointer motion
  a <x> <y>            absolute pointer position (screen pixels)
  c <0|1>              hide (0) / show (1) X's pointer, e.g. while a TV draws its own; it comes
                       back by itself when this connection ends
  b <button> <1|0>     X button press/release (1 left, 2 middle, 3 right, 4/5 wheel, 6/7 h-wheel, 8/9)
  k <keycode> <1|0>    X keycode press/release (Linux evdev scancode + 8)
  t <text>             type the text (the rest of the line, UTF-8), any characters and any layout:
                       a character missing from the keyboard map is put on a free keycode (as
                       xdotool does), taking the free keycodes in turn, so it keeps its key while
                       programs catch up and is reused next time. From the app's touchpad keyboard.
"""
import hmac, os, socketserver, sys, threading, time
from Xlib import X, XK, display
from Xlib.ext import xtest

TOKEN = os.environ["DOCKSTATION_TOKEN"]
PORT = int(os.environ.get("DOCKSTATION_INPUT_PORT", "47811"))
dpy = display.Display()
lock = threading.Lock()
root = dpy.screen().root
try:
    dpy.xfixes_query_version()   # XFixes must be negotiated before HideCursor
except Exception as e:
    print("no XFixes, pointer cannot be hidden:", e, file=sys.stderr)
    root = None


def set_hidden(hide):   # XFixes hide/show calls nest; each connection undoes its own
    if root is None:
        return
    if hide:
        root.xfixes_hide_cursor()
    else:
        root.xfixes_show_cursor()


SHIFT = dpy.keysym_to_keycode(XK.string_to_keysym("Shift_L"))
spare = []   # keycodes without keysyms (found once), used in turn


def spare_keycode():
    if not spare:
        first = dpy.display.info.min_keycode
        table = dpy.get_keyboard_mapping(first, dpy.display.info.max_keycode - first + 1)
        spare.extend(first + i for i, syms in enumerate(table) if not any(syms))
        spare.extend([] if spare else [255])
    code = spare.pop(0)
    spare.append(code)   # the oldest one is reused last
    return code


def type_text(text):
    for ch in text:
        o = ord(ch)
        keysym = o if 0x20 <= o <= 0x7E or 0xA0 <= o <= 0xFF else 0x01000000 | o   # X keysyms
        code, shift = next(((kc, i == 1) for kc, i in dpy.keysym_to_keycodes(keysym) if i in (0, 1)),
                           (None, False))
        remapped = code is None
        if remapped:
            code = spare_keycode()
            dpy.change_keyboard_mapping(code, [(keysym, keysym)])
            dpy.sync()
            time.sleep(0.03)   # let programs see the new mapping before the key press
        if shift:
            xtest.fake_input(dpy, X.KeyPress, SHIFT)
        xtest.fake_input(dpy, X.KeyPress, code)
        xtest.fake_input(dpy, X.KeyRelease, code)
        if shift:
            xtest.fake_input(dpy, X.KeyRelease, SHIFT)
        dpy.sync()
        if remapped:
            time.sleep(0.03)   # ... and handle the press before the next remapping


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        first = self.rfile.readline().decode(errors="replace").strip()
        if not hmac.compare_digest(first, "auth " + TOKEN):
            return
        hid = [False]   # did this connection hide the pointer?
        try:
            self.events(hid)
        finally:
            if hid[0]:
                with lock:
                    set_hidden(False)
                    dpy.flush()

    def events(self, hid):
        for raw in self.rfile:
            p = raw.decode(errors="replace").split()
            try:
                with lock:
                    if p[0] == "m":
                        xtest.fake_input(dpy, X.MotionNotify, detail=1, x=int(p[1]), y=int(p[2]))
                    elif p[0] == "a":
                        xtest.fake_input(dpy, X.MotionNotify, detail=0, x=int(p[1]), y=int(p[2]))
                    elif p[0] == "c" and (p[1] == "0") != hid[0]:
                        hid[0] = p[1] == "0"
                        set_hidden(hid[0])
                    elif p[0] == "b":
                        xtest.fake_input(dpy, X.ButtonPress if p[2] == "1" else X.ButtonRelease, int(p[1]))
                    elif p[0] == "k":
                        xtest.fake_input(dpy, X.KeyPress if p[2] == "1" else X.KeyRelease, int(p[1]))
                    elif p[0] == "t":
                        type_text(raw.decode(errors="replace")[2:].rstrip("\n"))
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
q -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary><Alt>p' -n -t string -s 'dockstation-play-tab'
# Ctrl+Alt+M: pointer <-> direct touch for Linux on the phone screen (the key bar's TOUCH key sends it)
q -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary><Alt>m' -n -t string -s 'dockstation touchmode'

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
# The wallpaper as a PNG (see the install): for each screen and workspace still on XFCE's default
# SVG, never over a picture someone chose. Zoomed, as the default is.
png=/usr/local/share/backgrounds/dockstation-xfce-x.png
if [[ -f $png ]]; then
  workspaces=$(q -c xfwm4 -p /general/workspace_count 2>/dev/null || echo 4)
  for mon in $(xrandr --listmonitors 2>/dev/null | awk 'NR > 1 { print $NF }'); do
    for (( ws = 0; ws < workspaces; ws++ )); do
      p=/backdrop/screen0/monitor$mon/workspace$ws
      img=$(q -c xfce4-desktop -p "$p/last-image" 2>/dev/null)
      [[ -z $img || $img == /usr/share/backgrounds/xfce/xfce-x.svg ]] || continue
      q -c xfce4-desktop -p "$p/last-image" -n -t string -s "$png"
      q -c xfce4-desktop -p "$p/image-style" -n -t int -s 5
    done
  done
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
