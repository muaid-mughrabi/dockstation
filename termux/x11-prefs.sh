#!/data/data/com.termux/files/usr/bin/bash
# Termux:X11 app preferences for desktop use on an external monitor. Runs inside Termux.
# Safe to re-run; the app applies them immediately.
set -euo pipefail
termux-x11-preference \
  fullscreen:true \
  hideCutout:true \
  displayResolutionMode:native \
  showAdditionalKbd:false
# fullscreen + hideCutout   -> X gets the whole monitor (2560x1440), no Android bars
# displayResolutionMode     -> native: X resolution follows the monitor, no scaling blur
# showAdditionalKbd:false   -> hide the touch key bar (ESC/CTRL/...); a real keyboard is used
