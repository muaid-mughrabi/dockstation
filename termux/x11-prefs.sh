#!/data/data/com.termux/files/usr/bin/bash
# Termux:X11 app preferences for desktop use on an external monitor. Runs inside Termux.
# Safe to re-run; the app applies them immediately.
set -euo pipefail
# The key bar (shown while Linux is on the phone screen, see dockstationd's x11_profile): Termux:X11's
# default keys, with its last key (Preferences) moved to the swipe-up of a TOUCH key that switches
# between direct touch and a pointer (it sends Ctrl+Alt+M; Linux runs "dockstation touchmode").
KEYS="[['ESC','/',{key: '-', popup: '|'},'HOME','UP',{key: 'END', popup: 'ZOOM_IN'},{key: 'PGUP', popup: 'ZOOM_OUT'},{key: 'KEYBOARD', popup: 'ZOOM_RESET'}], ['TAB','CTRL','ALT','LEFT','DOWN','RIGHT','PGDN',{macro: 'CTRL ALT m', display: 'TOUCH', popup: 'PREFERENCES'}]]"
termux-x11-preference \
  fullscreen:true \
  hideCutout:true \
  displayResolutionMode:native \
  showAdditionalKbd:false \
  pointerCapture:true \
  showIMEWhileExternalConnected:false
# Not through termux-x11-preference: it cuts values at every ":" (the key bar needs them; it stored
# "[['ESC','/',{key" and once hung for 10 minutes). The broadcast it sends takes the value whole.
timeout 20 am broadcast -a com.termux.x11.CHANGE_PREFERENCE -p com.termux.x11 \
  --es extra_keys_config "$KEYS" > /dev/null
# fullscreen + hideCutout   -> X gets the whole monitor (2560x1440), no Android bars
# displayResolutionMode     -> native: X resolution follows the monitor, no scaling blur
# showAdditionalKbd:false   -> hide the touch key bar (ESC/CTRL/...); a real keyboard is used.
#                              dockstationd turns it on (and direct touch) while Linux is on the
#                              phone screen, and off again for a monitor (x11_profile)
# pointerCapture:true       -> the app owns the mouse, so Android never sees the pointer hit a
#                              screen edge; otherwise its navigation bar (bottom) and window
#                              caption (top) pop up over the panels, and clicking them leaves
#                              the Linux desktop
# showIMEWhileExternalConnected:false
#                           -> no Android keyboard toolbar (keyboard/emoji/language buttons)
#                              floating over the Linux desktop when a keyboard is connected
