#!/data/data/com.termux/files/usr/bin/bash
# Start/stop the Termux:X11 display server (display :0). Runs inside Termux.
#
#   x11.sh start   start the X server in the background (no-op if running)
#   x11.sh stop    stop it and everything drawing on it
#   x11.sh status
set -u
STATE="$HOME/.pocket-desktop"; mkdir -p "$STATE"
PIDFILE="$STATE/x11.pid"
SOCKET="$PREFIX/tmp/.X11-unix/X0"
LOCK="$PREFIX/tmp/.X0-lock"

running() { [[ -f $PIDFILE ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }
answers() { DISPLAY=:0 xdpyinfo > /dev/null 2>&1; }

case "${1:-status}" in
  start)
    if running && answers; then echo "X server already running (pid $(cat "$PIDFILE"))"; exit 0; fi
    rm -f "$SOCKET" "$LOCK"                       # leftovers from a previous server
    setsid termux-x11 :0 -ac > "$STATE/x11.log" 2>&1 < /dev/null &
    echo $! > "$PIDFILE"
    for _ in $(seq 1 40); do answers && break; sleep 0.25; done
    if answers; then echo "X server started on :0 (pid $(cat "$PIDFILE"))"
    else echo "X server did not come up; see $STATE/x11.log"; tail -20 "$STATE/x11.log"; exit 1; fi ;;
  stop)
    if running; then kill -- -"$(cat "$PIDFILE")" 2>/dev/null || kill "$(cat "$PIDFILE")"; fi
    rm -f "$PIDFILE" "$SOCKET" "$LOCK"; echo "X server stopped" ;;
  status)
    if running && answers; then echo "running (pid $(cat "$PIDFILE"))"; else echo "stopped"; fi ;;
  *) echo "usage: $0 start|stop|status" >&2; exit 2 ;;
esac
