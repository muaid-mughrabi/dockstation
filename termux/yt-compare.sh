#!/data/data/com.termux/files/usr/bin/bash
# Compare YouTube playback in normal Brave vs Brave (GPU). Runs inside Termux while the
# desktop is running. Closes any open Brave first (tabs are restored next time).
#
#   yt-compare.sh [video-id] [seconds] [quality...]     e.g. yt-compare.sh aqz-KE-bpKQ 30 hd1080 hd720
# Uses a throw-away Brave profile, so restored tabs cannot skew results and the real profile
# is not touched.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
STATE="$HOME/.dockstation"
LINUX_USER=$(cat "$STATE/linux-user" 2>/dev/null || echo user)
VIDEO=${1:-aqz-KE-bpKQ}; SECONDS_EACH=${2:-30}; shift 2 2>/dev/null
QUALITIES=("${@:-hd1080}")
cp "$HERE/yt-bench.py" "$PREFIX/tmp/yt-bench.py"

in_debian() {
  proot-distro login --isolated --shared-tmp --user "$LINUX_USER" \
    -e DISPLAY=:0 -e LIBGL_DRI3_DISABLE=1 -e NO_AT_BRIDGE=1 -e PULSE_SERVER=tcp:127.0.0.1 \
    -e YT_BLOCK_CODECS="${YT_BLOCK_CODECS:-}" -e YT_FULLSCREEN="${YT_FULLSCREEN:-}" -e YT_EMBED="${YT_EMBED:-}" \
    debian -- "$@" 2>> "$STATE/bench-stderr.log"
  # (no "2> >(grep ...)" here: proot waits for that filter and the filter waits for proot)
}
stop_brave() {
  pgrep -f '^/opt/brave.com/brave/brave' | xargs -r kill 2>/dev/null
  for _ in $(seq 1 20); do pgrep -f '^/opt/brave.com/brave/brave' > /dev/null || return 0; sleep 0.5; done
  pgrep -f '^/opt/brave.com/brave/brave' | xargs -r kill -9 2>/dev/null
}
start_brave() {   # $1 = "" or "gpu"
  local launcher=(env DOCKSTATION_NO_GPU=1 /usr/local/bin/brave)   # "cpu": no GPU at all
  [[ $1 == gpu ]] && launcher=(/usr/local/bin/gpu /usr/local/bin/brave --ignore-gpu-blocklist --disable-gpu-rasterization)
  # The phone's GPU directly: Mesa built with Turnip for KGSL (/opt/mesa-kgsl, see debian/gpu-turnip.sh).
  # Brave's launcher adds the ANGLE/Vulkan flags; TURNIP_FLAGS=--use-angle=gl measures Zink instead.
  [[ $1 == turnip ]] && launcher=(/usr/local/bin/turnip /usr/local/bin/brave --ignore-gpu-blocklist ${TURNIP_FLAGS:-})
  setsid nohup proot-distro login --isolated --shared-tmp --no-kill-on-exit --user "$LINUX_USER" \
    -e DISPLAY=:0 -e LIBGL_DRI3_DISABLE=1 -e NO_AT_BRIDGE=1 -e PULSE_SERVER=tcp:127.0.0.1 \
    debian -- "${launcher[@]}" ${BRAVE_WINDOW:---start-maximized} --remote-debugging-port=9222 --remote-allow-origins='*' \
    --autoplay-policy=no-user-gesture-required --hide-crash-restore-bubble \
    --user-data-dir=/tmp/brave-bench-profile --no-first-run about:blank \
    > "$STATE/brave-bench.log" 2>&1 < /dev/null &
  for _ in $(seq 1 60); do curl -s http://127.0.0.1:9222/json/version > /dev/null && return 0; sleep 1; done
  echo "Brave did not start (see $STATE/brave-bench.log)" >&2; return 1
}

for quality in "${QUALITIES[@]}"; do
  for mode in ${MODES:-cpu gpu}; do
    stop_brave
    start_brave "$([[ $mode != cpu ]] && echo "$mode")" || exit 1
    sleep 5
    in_debian python3 /tmp/yt-bench.py "$mode" "$VIDEO" "$SECONDS_EACH" "$quality"
  done
done
stop_brave
rm -rf "$PREFIX/tmp/brave-bench-profile"
