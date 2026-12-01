#!/data/data/com.termux/files/usr/bin/bash
# Termux:X11 app preferences for desktop use on an external monitor. Runs inside Termux.
# Safe to re-run; the app applies them immediately.
set -euo pipefail
termux-x11-preference \
  fullscreen:true \
  hideCutout:true \
  displayResolutionMode:native \
  showAdditionalKbd:false \
  pointerCapture:true \
  showIMEWhileExternalConnected:false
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
