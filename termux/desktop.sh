#!/data/data/com.termux/files/usr/bin/bash
# Start/stop the whole Dockstation. Runs inside Termux.
#
#   desktop.sh start    X server + audio + XFCE session in Debian, then show it
#   desktop.sh stop     end the XFCE session, audio and X server
#   desktop.sh status
#   desktop.sh token    print the input token (dockstationd hands it to the app)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
STATE="$HOME/.dockstation"; mkdir -p "$STATE"
SESSION_PID="$STATE/session.pid"
INPUT_PID="$STATE/input.pid"
TOKEN_FILE="$STATE/input.token"   # shared secret between the Dockstation app and dockstation-input
LINUX_USER=$(cat "$STATE/linux-user" 2>/dev/null || echo user)
# Linux's hostname from ~/.dockstation/hostname (e.g. "mypc"; proot-distro's default is "localhost").
# Programs that name the machine after its hostname show it. Needs proot-distro with --hostname.
hostname_opt() {
  local h; h=$(cat "$STATE/hostname" 2>/dev/null) || return 0
  [[ $h =~ ^[a-z0-9][a-z0-9-]{0,62}$ ]] && printf -- '--hostname %s' "$h"
}
# Phone folders listed in ~/.dockstation/shared-folders appear in Linux.
source "$HERE/shared-folders.sh"

# On the Play Store build of Termux, programs run via Android's linker, so the process name is
# not the program name: match on the full command path instead of using pgrep -x.
pulse_pids() { pgrep -f "^$PREFIX/bin/pulseaudio( |\$)"; }
virgl_pids() { pgrep -f "^($PREFIX/bin/)?virgl_test_server_android( |\$)"; }
session_running() { [[ -f $SESSION_PID ]] && kill -0 "$(cat "$SESSION_PID")" 2>/dev/null; }
input_running() { [[ -f $INPUT_PID ]] && kill -0 "$(cat "$INPUT_PID")" 2>/dev/null; }
# Ask the desktop's programs to quit (SIGTERM, what a normal shutdown sends) before the session ends:
# browsers then save their state and tabs and open normally next time, instead of "closed
# unexpectedly" plus recovery. Not proot itself (it would end at once and kill everything, its
# --kill-on-exit) nor the desktop's own parts, which go with the session afterwards.
CORE='proot$|(^|/)(xfce4-session|xfwm4|xfce4-panel|xfdesktop|xfsettingsd|xfconfd|wrapper-2[.]0|Thunar|dbus-launch|dbus-daemon|bash|sh)$'
session_apps() {   # pids of programs in the session $1 (its session id) apart from the CORE ones
  ps -e -o pid=,sid=,comm= | awk -v s="$1" -v core="$CORE" '$2 == s && $3 !~ core {print $1}'
}
close_apps() {   # $1 = session id; waits up to 15 s
  local pids i
  pids=$(session_apps "$1")
  [[ -n $pids ]] || return 0
  kill -TERM $pids 2>/dev/null
  for i in $(seq 30); do
    [[ -z $(session_apps "$1") ]] && return 0
    sleep 0.5
  done
  echo "Some programs did not quit within 15 s: ending them" >&2
}
token() {
  [[ -s $TOKEN_FILE ]] || { head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 32 > "$TOKEN_FILE"; chmod 600 "$TOKEN_FILE"; }
  cat "$TOKEN_FILE"
}

# PulseAudio: Termux's defaults + the TCP socket Debian uses + a "Phone speaker" output whose
# sound the Dockstation app plays on the built-in speaker (Android otherwise sends everything to
# its current output, e.g. the monitor). See app/…/AudioBridge.java.
write_pulse_config() {
  cat > "$STATE/dockstation.pa" <<EOF
.include $PREFIX/etc/pulse/default.pa
load-module module-native-protocol-tcp auth-ip-acl=127.0.0.1 auth-anonymous=1
load-module module-null-sink sink_name=phone_speaker rate=48000 channels=2 sink_properties='device.description="Phone speaker"'
load-module module-simple-protocol-tcp listen=127.0.0.1 port=47812 record=true playback=false source=phone_speaker.monitor format=s16le rate=48000 channels=2
update-sink-proplist OpenSL_ES_sink device.description="Android output (monitor, Bluetooth, headphones)"
EOF
}

case "${1:-status}" in
  start)
    termux-wake-lock 2>/dev/null || true          # keep Termux alive in the background
    "$HERE/x11.sh" start || exit 1
    # Audio: Debian apps talk to Termux's PulseAudio over localhost.
    # Run it detached in the foreground mode: "--start" daemonises but dies with the shell
    # that launched it (e.g. an SSH session).
    if ! pulse_pids > /dev/null; then
      write_pulse_config
      setsid pulseaudio --exit-idle-time=-1 -n -F "$STATE/dockstation.pa" \
        > "$STATE/pulseaudio.log" 2>&1 < /dev/null &
    fi
    # GPU: VirGL server draws with Android's Adreno driver; apps opt in with "gpu <app>"
    # (GALLIUM_DRIVER=virpipe), talking to it through the shared tmp dir.
    if ! virgl_pids > /dev/null; then
      setsid virgl_test_server_android > "$STATE/virgl.log" 2>&1 < /dev/null &
    fi
    if session_running; then
      echo "XFCE already running (pid $(cat "$SESSION_PID"))"
    else
      # Browsers lock their profile with "<hostname>-<pid>". When Termux is killed the lock stays,
      # and after a hostname change Chromium-based browsers think the profile is open on another
      # computer. A fresh session has no browser running yet, so stale locks can go.
      if ! pgrep -f '^/opt/brave.com/|/chrom(e|ium)( |$)' > /dev/null; then
        rm -f "$PREFIX/var/lib/proot-distro/containers/debian/rootfs/home/$LINUX_USER/.config/"{BraveSoftware/Brave-Browser,chromium,google-chrome}/Singleton{Lock,Socket,Cookie}
      fi
      # --no-sysvipc (also in in-session.sh, in-debian.sh, cast.sh): proot's System V shared-memory
      # emulation cannot start its helper here ('expected absolute path: "--shm-helper"') and the
      # asking program dies (xfdesktop on a screen-size change: black wallpaper). Without it,
      # shmget simply fails and X programs draw without MIT-SHM. Setup log 41.
      mapfile -t shares < <(shared_folders)
      setsid proot-distro login --isolated --shared-tmp --no-sysvipc --user "$LINUX_USER" $(hostname_opt) \
        "${shares[@]}" \
        -e DISPLAY=:0 -e PULSE_SERVER=tcp:127.0.0.1 -e NO_AT_BRIDGE=1 -e LIBGL_DRI3_DISABLE=1 \
        debian -- dbus-launch --exit-with-session startxfce4 > "$STATE/xfce.log" 2>&1 < /dev/null &
      echo $! > "$SESSION_PID"
      echo "XFCE started (pid $!) as $LINUX_USER"
    fi
    # Keyboard/mouse receiver: the app forwards external input here while the phone has focus.
    if ! input_running; then
      setsid proot-distro login --isolated --shared-tmp --no-sysvipc --user "$LINUX_USER" $(hostname_opt) \
        -e DISPLAY=:0 -e DOCKSTATION_TOKEN="$(token)" \
        debian -- /usr/local/bin/dockstation-input > "$STATE/input.log" 2>&1 < /dev/null &
      echo $! > "$INPUT_PID"
    fi
    # Showing it on the monitor is done by dockstationd via the Dockstation app (Termux's own
    # "am start" cannot choose a display and would put Linux on the phone screen).
    ;;
  stop)
    if session_running; then
      close_apps "$(cat "$SESSION_PID")"   # setsid: the session id is the launcher's pid
      kill -- -"$(cat "$SESSION_PID")" 2>/dev/null || kill "$(cat "$SESSION_PID")"
    fi
    rm -f "$SESSION_PID"
    if input_running; then kill -- -"$(cat "$INPUT_PID")" 2>/dev/null || kill "$(cat "$INPUT_PID")"; fi
    rm -f "$INPUT_PID"
    pulse_pids | xargs -r kill 2>/dev/null || true
    virgl_pids | xargs -r kill 2>/dev/null || true
    "$HERE/x11.sh" stop
    termux-wake-unlock 2>/dev/null || true
    echo "Desktop stopped" ;;
  status)
    echo "X server: $("$HERE/x11.sh" status)"
    if session_running; then echo "XFCE:     running (pid $(cat "$SESSION_PID"))"; else echo "XFCE:     stopped"; fi
    pulse_pids > /dev/null && echo "Audio:    running" || echo "Audio:    stopped"
    virgl_pids > /dev/null && echo "GPU:      VirGL server running" || echo "GPU:      VirGL server stopped"
    input_running && echo "Input:    receiver running" || echo "Input:    receiver stopped" ;;
  token) token ;;
  *) echo "usage: $0 start|stop|status" >&2; exit 2 ;;
esac
