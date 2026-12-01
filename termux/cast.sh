#!/data/data/com.termux/files/usr/bin/bash
# cast.sh: the Linux desktop (picture and sound) on a Chromecast, over the Wi-Fi. Runs inside Termux.
#
# Nothing is installed on the TV and no Google registration is needed: the Chromecast's own
# mirroring receiver (the one Chrome's "Cast tab" uses) plays a Cast Streaming session, which
# Google's Open Screen sender (BSD licence; built with debian/cast/build.sh, installed in Debian as
# /usr/local/bin/dockstation-cast-sender) sends: Linux's X screen and a "TV" sound output, encoded
# on the phone's CPU (VP8 + Opus). dockstationd sets Linux to 1920x1080 meanwhile (its "cast"
# command; the Dockstation icon's long-press menu: Cast to TV).
#
#   cast.sh find            the Chromecasts on the Wi-Fi: "<ip> <name>" lines (cast.py)
#   cast.sh start <ip> [name]
#   cast.sh stop
#   cast.sh status          exit 0 while casting
#   cast.sh installed       exit 0 if the sender is installed in Debian
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
STATE="$HOME/.dockstation"; mkdir -p "$STATE"
PIDFILE="$STATE/cast.pid"
LOG="$STATE/cast.log"
SENDER=/usr/local/bin/dockstation-cast-sender
ROOTFS="$PREFIX/var/lib/proot-distro/containers/debian/rootfs"
[[ -d $ROOTFS ]] || ROOTFS="$PREFIX/var/lib/proot-distro/installed-rootfs/debian"

running() { [[ -f $PIDFILE ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; }
setting() {   # file default — a number from ~/.dockstation/<file>, else the default
  local v; v=$(cat "$STATE/$1" 2>/dev/null)
  [[ $v =~ ^[0-9]+$ ]] && echo "$v" || echo "$2"
}

# Sound: a "TV" output in Linux's PulseAudio (a null sink whose monitor the sender reads), made the
# default while casting, with everything playing moved to it; the previous output comes back after.
tv_sound_on() {
  pactl list short sinks 2>/dev/null | grep -q $'\ttv\t' && return
  pactl get-default-sink > "$STATE/cast.prev-sink" 2>/dev/null
  # The single quotes are PulseAudio's (its argument parser), so they are inside the argument.
  pactl load-module module-null-sink sink_name=tv rate=48000 channels=2 \
    "sink_properties='device.description=\"TV (Chromecast)\"'" > "$STATE/cast.module" 2>/dev/null || return
  move_sound_to tv
}
tv_sound_off() {
  local prev; prev=$(cat "$STATE/cast.prev-sink" 2>/dev/null)
  [[ -n $prev && $prev != tv ]] || prev=OpenSL_ES_sink
  move_sound_to "$prev"
  [[ -s $STATE/cast.module ]] && pactl unload-module "$(cat "$STATE/cast.module")" 2>/dev/null
  rm -f "$STATE/cast.module" "$STATE/cast.prev-sink"
}
move_sound_to() {
  local input
  pactl set-default-sink "$1" 2>/dev/null
  for input in $(pactl list short sink-inputs 2>/dev/null | cut -f1); do
    pactl move-sink-input "$input" "$1" 2>/dev/null
  done
}

sender_pids() {   # the sender itself (inside proot), not proot or its launcher
  pgrep -f "^$SENDER " 2>/dev/null
}

case "${1:-status}" in
  find) exec python3 "$HERE/cast.py" find ;;
  installed) [[ -x $ROOTFS$SENDER ]] ;;
  status) running ;;
  start)
    ip=${2:-}; name=${3:-}
    [[ $ip =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "usage: $0 start <ip> [name]" >&2; exit 2; }
    running && "$0" stop
    [[ -x $ROOTFS$SENDER ]] || { echo "the sender is not installed (see debian/cast/build.sh)" >&2; exit 1; }
    tv_sound_on
    echo "$ip $name" > "$STATE/cast-target"
    [[ $(stat -c %s "$LOG" 2>/dev/null || echo 0) -gt 5000000 ]] && mv -f "$LOG" "$LOG.old"
    echo "$(date '+%F %T') casting to $ip ($name)" >> "$LOG"
    # One encode thread (proot makes thread synchronisation very slow: 4 threads were 6x slower);
    # 85 ms receiver buffer instead of 400 (~cast-delay-ms; measured on home Wi-Fi: 100 and 85 ms
    # 1.6 % late frames, 70 ms 5.6 %). The screen through MIT-SHM 1.2 (the X server passes the
    # memory as a file descriptor; proot's System V shared memory, which FFmpeg's x11grab would
    # use, fails here), 30 frames per second (~cast-fps; at 60 one encode thread cannot keep up).
    # The log without the per-packet lines (resends, drops: 46 MB in 25 minutes otherwise).
    export DELAY_MS FPS LOG SENDER ip
    DELAY_MS=$(setting cast-delay-ms 85) FPS=$(setting cast-fps 30)
    setsid bash -c 'proot-distro login --isolated --shared-tmp --no-sysvipc debian -- \
      env DISPLAY=:0 PULSE_SERVER=tcp:127.0.0.1 CAST_THREADS=1 \
      CAST_DELAY_MS="$DELAY_MS" CAST_FPS="$FPS" \
      CAST_AUDIO=live:pulse:tv.monitor CAST_SIZE=1920x1080 \
      "$SENDER" "$ip:8009" live:xshm::0 2>&1 < /dev/null \
      | grep -av --line-buffered -E "KICKSTART|RETRANSMITTING|Dropping:|MAX_DURATION_IN_FLIGHT" >> "$LOG"' &
    echo $! > "$PIDFILE"
    ;;
  stop)
    if running; then
      # SIGINT to the sender: it ends the session, and the TV leaves the mirroring screen.
      for pid in $(sender_pids); do kill -INT "$pid" 2>/dev/null; done
      for _ in $(seq 1 30); do running || break; sleep 0.2; done
      running && kill -KILL -- -"$(cat "$PIDFILE")" 2>/dev/null
    fi
    rm -f "$PIDFILE"
    tv_sound_off
    echo "$(date '+%F %T') stopped" >> "$LOG"
    ;;
  *) echo "usage: $0 find | start <ip> [name] | stop | status | installed" >&2; exit 2 ;;
esac
