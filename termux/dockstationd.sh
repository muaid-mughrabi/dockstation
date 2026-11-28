#!/data/data/com.termux/files/usr/bin/bash
# dockstationd: the Termux-side background helper. Runs inside Termux.
#
#   - monitor plugged in   -> start the desktop and show it full screen on the monitor
#   - monitor unplugged    -> release the wake lock and return the phone to its home screen
#   - keeps sshd running (for maintenance from a computer)
#   - takes commands from the Linux desktop through a FIFO in the shared tmp dir:
#       echo android > /tmp/dockstation.cmd     (inside Debian; see /usr/local/bin/dockstation)
#
#   dockstationd.sh ensure    start in the background unless already running (used by ~/.bashrc)
#   dockstationd.sh stop | status | run
#
# Showing things on the monitor is done by the Dockstation app (app/), because Android only lets
# an app, not Termux's shell, open a screen on a chosen display.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
STATE="$HOME/.dockstation"; mkdir -p "$STATE"
PIDFILE="$STATE/dockstationd.pid"
LOG="$STATE/dockstationd.log"
FIFO="$PREFIX/tmp/dockstation.cmd"
POLL_SECONDS=3

running() { [[ -f $PIDFILE ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

external_display() {   # id of the connected external display, empty if none
  cmd display get-displays 2>/dev/null | grep 'type EXTERNAL' | grep -oE 'displayId [0-9]+' \
    | head -1 | cut -d' ' -f2
}
app() {   # cmd [display]
  am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND \
    --es cmd "$1" ${2:+--ei display "$2"} > /dev/null 2>&1
}
display_size() {   # "WxH" of display $1 as Android reports it
  cmd display get-displays 2>/dev/null | grep "displayId $1," | grep -oE 'real [0-9]+ x [0-9]+' \
    | head -1 | awk '{print $2"x"$4}'
}
x_size() { DISPLAY=:0 xdpyinfo 2>/dev/null | awk '/dimensions:/ {print $2; exit}'; }
show_linux() {   # display; retry until Linux really fills it (a re-plugged monitor can get the
                 # old floating window back at its old size if asked too early)
  local want got
  for _ in 1 2 3; do
    app linux "$1"; sleep 3
    want=$(display_size "$1"); got=$(x_size)
    [[ -n $want && $want == "$got" ]] && return 0
    log "Linux is $got on a $want display; asking again"
  done
}
ensure_sshd() {
  pgrep -f "^$PREFIX/bin/sshd( |\$)" > /dev/null || sshd 2>> "$LOG"
}

run() {
  echo $$ > "$PIDFILE"
  log "started (pid $$)"
  [[ -p $FIFO ]] || { rm -f "$FIFO"; mkfifo -m 600 "$FIFO"; }
  exec 3<> "$FIFO"          # read-write: opening never blocks, and writers never see "no reader"
  local shown="" line
  while true; do
    ensure_sshd
    local d; d=$(external_display)
    if [[ -n $d && $d != "$shown" ]]; then
      log "monitor connected (display $d): starting desktop"
      "$HERE/desktop.sh" start >> "$LOG" 2>&1
      show_linux "$d"
      shown=$d
    elif [[ -z $d && -n $shown ]]; then
      log "monitor disconnected: desktop keeps running, wake lock released"
      termux-wake-unlock 2>/dev/null
      app home
      shown=""
    fi
    if read -r -t "$POLL_SECONDS" -u 3 line; then
      case $line in
        android) log "switch to android"; [[ -n $shown ]] && app android "$shown" ;;
        linux) log "switch to linux"; [[ -n $shown ]] && show_linux "$shown" ;;
        *) log "ignored command: $line" ;;
      esac
    fi
  done
}

case "${1:-status}" in
  ensure)
    running && exit 0
    setsid nohup "$0" run > /dev/null 2>&1 < /dev/null &
    ;;
  run) running && { echo "already running" >&2; exit 1; }; run ;;
  stop)
    running && kill "$(cat "$PIDFILE")"; rm -f "$PIDFILE"; echo "dockstationd stopped" ;;
  status)
    if running; then echo "running (pid $(cat "$PIDFILE"))"; else echo "stopped"; fi
    tail -3 "$LOG" 2>/dev/null ;;
  *) echo "usage: $0 ensure|run|stop|status" >&2; exit 2 ;;
esac
