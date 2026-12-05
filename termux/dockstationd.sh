#!/data/data/com.termux/files/usr/bin/bash
# dockstationd: the Termux-side background helper. Runs inside Termux.
#
#   - monitor plugged in   -> start the desktop and show it full screen on the monitor
#   - monitor unplugged    -> pause media, go home; stop the desktop once unused, if configured
#   - "Linux Desktop" tapped on the phone (app -> request.py) -> start the desktop if stopped
#   - TV stream (stream.py): its virtual screen counts as a monitor while a TV is connected
#   - Cast to TV (the icon's long-press menu -> request.py -> "cast"): Linux at 1920x1080 on a
#     Chromecast (cast.sh), the phone as its touch screen and keyboard; again: stop
#   - keeps sshd, the stream relay and your always-on services (~/.dockstation/services) running
#   - takes commands from the Linux desktop through a FIFO in the shared tmp dir:
#       echo android > /tmp/dockstation.cmd     (inside Debian; see /usr/local/bin/dockstation)
#       play <url> <seconds>: the video in mpv on X, with the phone's hardware decoder
#       touchmode: Linux on the phone screen: touch <-> pointer
#       cast [<ip> [name]]: start or stop casting Linux to a Chromecast (with an address: to that
#       one, which the app's TV picker chose; without: the first found, or stop while casting)
#       update: install the newest Dockstation release (update.py apply; the app's Touchpad screen
#       shows an "Update Dockstation to <version>" bar while there is one: update.py check, daily)
#
#   dockstationd.sh ensure    start in the background unless already running (used by ~/.bashrc)
#   dockstationd.sh restart   a new dockstationd (after an update), keeping the desktop, a cast,
#                             the monitor and the services as they are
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

external_display() {   # id of the monitor (USB-C/HDMI, Miracast, or the TV stream), empty if none
  local displays d; displays=$(cmd display get-displays 2>/dev/null)
  d=$(grep -E 'type (EXTERNAL|WIFI)' <<< "$displays" | grep -oE 'displayId [0-9]+' | head -1 | cut -d' ' -f2)
  if [[ -z $d && -f $STATE/stream.display ]]; then   # written by stream.py while a TV is connected
    d=$(< "$STATE/stream.display")
    grep -q "displayId $d," <<< "$displays" || d=""
  fi
  echo "$d"
}
app() {   # cmd [display] — also hands the app the input token (explicit broadcast to its receiver)
  broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND \
    --es cmd "$1" ${2:+--ei display "$2"} --es token "$("$HERE/desktop.sh" token)"
}
# An Android broadcast; success = the receiver answered ("Broadcast completed"; Termux:X11's "Done"
# may come with result code 2, which is passed on as the exit status, so that alone does not tell).
# Android's own "cmd activity" takes ~60 ms; Termux's `am` starts a Java process (~1.4 s), so it is
# only the fallback. An app may broadcast only as its own Android user, hence --user. The answer is
# read with bash's own `read` from a file: no pipe or grep (each program costs ~30 ms on a phone).
ANDROID_USER=$(( $(id -u) / 100000 ))
broadcast() {   # am broadcast arguments
  # One answer file per process (the main loop keeps reusing its own; subshells remove theirs).
  local out="$PREFIX/tmp/dockstation-broadcast.$BASHPID" l ok=1
  timeout 5 /system/bin/cmd activity broadcast --user "$ANDROID_USER" "$@" > "$out" 2>&1
  while read -r l; do [[ $l == "Broadcast completed"* ]] && { ok=0; break; }; done < "$out"
  [[ $BASHPID == "$$" ]] || rm -f "$out"
  (( ok == 0 )) && return 0
  timeout 20 am broadcast "$@" 2>&1 | grep -q 'Broadcast completed'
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
# Termux:X11 settings for the screen Linux is on. Monitor: a real keyboard and mouse, so no key
# bar, touch as a trackpad (x11-prefs.sh). Phone screen: touch is the input, so the key bar (Esc,
# Ctrl, Alt, Tab, arrows; its keyboard key opens Android's keyboard, which types into Linux; swipe
# down hides or shows the bar) and the touch mode chosen with "touchmode" (~/.dockstation/phone-touch:
# direct = tap where you mean, the default; pointer = steer a pointer like on a touchpad).
# Touch = Termux:X11's "Simulated touchscreen" (2: a touch is a mouse click/drag at that spot), not
# "Direct touch" (3): after a direct touch Termux:X11 hides its pointer until it gets input of its own,
# so a monitor plugged in afterwards showed no pointer at all (setup log 37/38).
# Kept in variables too, so the toggle starts no helper program.
phone_touch=$(cat "$STATE/phone-touch" 2>/dev/null)
KEYS_BASE=$(sed -n "s/^KEYS=\"\(.*\)\"\$/\1/p" "$HERE/x11-prefs.sh")
phone_touch_mode() { [[ $phone_touch == pointer ]] && echo 1 || echo 2; }
# Termux:X11 settings as one CHANGE_PREFERENCE broadcast (what termux-x11-preference sends, but
# one call for all of them, and values may contain ":", which termux-x11-preference cuts).
x11_set() {   # name value [name value ...]
  local args=()
  while (( $# >= 2 )); do args+=(--es "$1" "$2"); shift 2; done
  broadcast -a com.termux.x11.CHANGE_PREFERENCE -p com.termux.x11 "${args[@]}"
}
keys_for() {   # touch mode -> the key bar (x11-prefs.sh's KEYS) with the mode key named after it
  local label=TOUCH; [[ $1 == pointer ]] && label=POINTER
  REPLY=${KEYS_BASE/"display: 'TOUCH'"/"display: '$label'"}
}
phone_keys() { keys_for "$phone_touch"; echo "$REPLY"; }
# A mouse while casting: the TV shows the pointer ~0.15 s late, so a slower pointer is easier to
# aim (~/.dockstation/cast-pointer-speed, % of normal, default 60). Termux:X11's factor is the only
# speed setting: it sends the mouse to X as positions (no X acceleration; X's own pointer control
# is not implemented there: BadImplementation).
cast_pointer_speed() {
  local s; s=$(cat "$STATE/cast-pointer-speed" 2>/dev/null)
  [[ $s =~ ^[0-9]+$ ]] && echo "$s" || echo 60
}
x11_profile() {   # phone | monitor | cast
  [[ $1 == "${x11_profile_now:-}" ]] && return 0
  case $1 in
    phone)
      x11_set showAdditionalKbd true additionalKbdVisible true touchMode "$(phone_touch_mode)" \
        displayResolutionMode native capturedPointerSpeedFactor 100 \
        extra_keys_config "$(phone_keys)" ;;
    cast)   # Linux at the TV's size; the phone shows it small and stays its touch screen and keys
      x11_set showAdditionalKbd true additionalKbdVisible true touchMode "$(phone_touch_mode)" \
        displayResolutionMode custom displayResolutionCustom 1920x1080 adjustResolution false \
        capturedPointerSpeedFactor "$(cast_pointer_speed)" extra_keys_config "$(phone_keys)" ;;
    *) x11_set showAdditionalKbd false touchMode 1 displayResolutionMode native \
         capturedPointerSpeedFactor 100 ;;
  esac || return 0   # Termux:X11 missing or not answering: try again at the next change
  x11_profile_now=$1
  log "Termux:X11 set up for the $1"
}
# Extra safety for the pointer on the monitor (the phone's touch mode no longer hides it, see
# phone_touch_mode): a real touch on the monitor makes Termux:X11 show its pointer and takes the
# focus there. Two short swipes, out and back, through the phone's own Wireless debugging, as the
# TV stream uses it (an accessibility gesture from the app never reached Termux:X11). Without
# Wireless debugging: nothing happens, and nothing depends on it.
reveal_pointer() {   # $1 = monitor display; at most every 5 s
  local d=$1 now serial size x y
  [[ -e $STATE/no-reveal ]] && return 0   # off (for tests: ~/.dockstation/no-reveal)
  now=$(date +%s)
  [[ -n $d ]] && (( now - ${revealed_at:-0} >= 5 )) || return 0
  revealed_at=$now
  (
    serial=$(timeout 30 python3 "$HERE/stream.py" check 2>/dev/null) || exit 0
    size=$(display_size "$d"); [[ $size == *x* ]] || exit 0
    x=$(( ${size%x*} / 2 )); y=$(( ${size#*x} / 2 ))
    timeout 10 adb -s "$serial" shell input touchscreen -d "$d" swipe $x $y $((x + 60)) $y 120
    timeout 10 adb -s "$serial" shell input touchscreen -d "$d" swipe $((x + 60)) $y $x $y 120
    log "pointer shown on display $d"
  ) > /dev/null 2>&1 &
}
toggle_touch_mode() {   # "touchmode": only for the phone screen (a monitor has a real mouse)
  [[ ${x11_profile_now:-} == phone || ${x11_profile_now:-} == cast ]] || { log "touchmode: only for Linux on the phone screen"; return; }
  # The switch itself first, and without $(...) (each is a subshell, ~30 ms here).
  local next=pointer mode=1; [[ $phone_touch == pointer ]] && { next=direct; mode=2; }
  phone_touch=$next; keys_for "$next"
  x11_set touchMode "$mode" extra_keys_config "$REPLY"   # the key shows the mode
  echo "$next" > "$STATE/phone-touch"
  local title="Touch mode" msg="Tap where you mean"
  [[ $next == pointer ]] && title="Pointer mode" msg="Steer the pointer like on a touchpad"
  ( timeout 20 "$HERE/in-session.sh" "notify-send -t 2500 -i input-touchpad '$title' '$msg'" \
      > /dev/null 2>&1 & )
  log "touch on the phone screen: $next"
}
notify() {   # title message — a notification on the Linux desktop (in the background)
  local t=${1//\'/} m=${2//\'/}   # inside single quotes below
  ( timeout 20 "$HERE/in-session.sh" "notify-send -t 4000 -i video-display '$t' '$m'" \
      > /dev/null 2>&1 & )
}
# Cast to TV ("cast"): only without a monitor (the monitor would take Linux's size back).
toggle_cast() {   # [ip [name]] — the TV the app's picker chose (another one while casting: switch)
  local ip=${1:-} name=${2:-}
  if "$HERE/cast.sh" status; then
    stop_cast "stopped"
    [[ -z $ip ]] && { notify "Casting stopped" ""; return; }
  fi
  if [[ -n $shown ]]; then
    log "cast: not while a monitor is connected"; notify "Cast to TV" "Unplug the monitor first"; return
  fi
  "$HERE/cast.sh" installed || { log "cast: the sender is not installed (debian/cast/build.sh)"; return; }
  "$HERE/desktop.sh" start >> "$LOG" 2>&1
  [[ -n $ip ]] || read -r ip name < <("$HERE/cast.sh" find 2>> "$LOG" | head -1)
  [[ -n $ip && -z $name ]] && name=Chromecast
  if [[ -z ${ip:-} ]]; then
    log "cast: no Chromecast found on the Wi-Fi"
    x11_profile phone; app linux 0
    notify "Cast to TV" "No Chromecast found on this Wi-Fi"
    return
  fi
  x11_profile cast
  app linux 0   # the phone shows Linux too: its touch screen and keyboard
  "$HERE/cast.sh" start "$ip" "$name" >> "$LOG" 2>&1
  casting=1
  log "casting to $ip ($name)"
  notify "Casting to $name" "Pick Cast to TV again to stop"
}
stop_cast() {   # why
  "$HERE/cast.sh" stop >> "$LOG" 2>&1
  casting=""
  log "cast $1"
  [[ -z $shown ]] && x11_profile phone
}
ensure_sshd_config() {
  # OpenSSH 9.8+ "PerSourcePenalties" blocks an address for up to 10 minutes after connections
  # that drop before login (timeouts, probes) — it locked out the maintenance computer.
  local c="$PREFIX/etc/ssh/sshd_config"
  grep -q '^PerSourcePenaltyExemptList' "$c" 2>/dev/null && return
  printf '\n# dockstation: never penalise the local network or the phone itself\nPerSourcePenaltyExemptList 127.0.0.0/8,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16\n' >> "$c"
  pkill -HUP -x sshd 2>/dev/null
}
ensure_sshd() {
  # Use sshd's PID file: the process name varies on this Termux build (sshd, linker64, full
  # path) and apps may not read /proc/net/tcp on Android 10+.
  local pidfile="$PREFIX/var/run/sshd.pid"
  [[ -f $pidfile ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null && return
  log "starting sshd"
  sshd -E "$STATE/sshd.log" 2>> "$LOG"
}
play_video() {   # url start-seconds — mpv-x (Termux, native) on the Linux desktop
  local url=$1 start=${2:-0}
  [[ $url =~ ^https?://[^[:space:]]+$ && $start =~ ^[0-9]+(\.[0-9]+)?$ ]] || { log "play: refused '$url'"; return; }
  command -v mpv > /dev/null || { log "play: mpv is not installed (pkg install mpv-x)"; return; }
  log "play: $url from ${start}s"
  # Arguments straight to mpv (no shell): the address cannot run anything.
  # Sound through Linux's PulseAudio (follows the output chosen there); plain X11 output (no GPU).
  DISPLAY=:0 PULSE_SERVER=tcp:127.0.0.1 setsid mpv --hwdec=mediacodec-copy --vo=x11 --ao=pulse --fs \
    --ytdl-format='bv*[height<=1080][fps<=60]+ba/b' --start="$start" \
    --force-window=immediate --keep-open=no -- "$url" >> "$STATE/mpv.log" 2>&1 < /dev/null &
}
# Always-on services: every executable ~/.dockstation/services/<name>.sh with the commands
#   status   exit 0 while it runs (check the real process; launchers like proot-distro may exit)
#   start    start it in the background and return
#   stop     (optional) stop it
#   busy     (optional) exit 0 while it is actually working (e.g. an agent running a task)
# is kept running whether or not a monitor is connected. The phone's CPU may sleep while nothing is
# docked; a line in the script asks to keep it awake:
#   # keep-awake        whenever the service runs (costs battery all the time)
#   # awake-when-busy   only while `busy` says it is working
# Output goes to ~/.dockstation/services/<name>.log.
SERVICES="$STATE/services"
services_need_awake() {
  local f
  for f in "$SERVICES"/*.sh; do
    [[ -x $f ]] || continue
    if grep -q '^# keep-awake' "$f"; then "$f" status > /dev/null 2>&1 && return 0; fi
    if grep -q '^# awake-when-busy' "$f"; then "$f" busy > /dev/null 2>&1 && return 0; fi
  done
  return 1
}
# Wake lock: held while docked or while a service needs it; changed only when that changes (each
# termux-wake-lock/unlock updates Termux's notification, which may vibrate).
awake=""
update_wake_lock() {   # $1 = 1 while docked
  local want=0
  if [[ $1 == 1 ]] || services_need_awake; then want=1; fi
  [[ $want == "$awake" ]] && return
  if [[ $want == 1 ]]; then termux-wake-lock 2>/dev/null; log "wake lock held"
  else termux-wake-unlock 2>/dev/null; log "wake lock released (the CPU may sleep)"; fi
  awake=$want
}
# The desktop (XFCE and its apps) only while in use: stopped once ~/.dockstation/desktop-idle-minutes
# minutes passed with no monitor, no input (touch on the phone screen, keyboard, mouse) and nothing
# playing (no file or 0: never). Services keep running. Checked at most once a minute.
desktop_idle_check() {   # $1 = epoch second the monitor went away (empty while docked)
  local minutes now ms playing
  [[ -n $1 ]] || return 0
  minutes=$(cat "$STATE/desktop-idle-minutes" 2>/dev/null) || return 0
  [[ $minutes =~ ^[0-9]+$ && $minutes -gt 0 ]] || return 0
  now=$(date +%s)
  (( now - $1 >= minutes * 60 && now - idle_checked >= 60 )) || return 0
  idle_checked=$now
  "$HERE/desktop.sh" status 2>/dev/null | grep -q "XFCE: *running" || return 0
  pgrep -x mpv > /dev/null && return 0   # a video in mpv (Ctrl+Alt+P)
  # X's idle time in ms (any touch, key or mouse resets it) and the number of playing players.
  read -r ms playing < <(timeout 30 "$HERE/in-session.sh" \
    'echo "$(xprintidle 2>/dev/null || echo -) $(playerctl --all-players status 2>/dev/null | grep -c Playing)"' \
    2>/dev/null | tail -1)
  [[ ${playing:-0} =~ ^[0-9]+$ && ${playing:-0} -gt 0 ]] && return 0
  [[ ${ms:-} =~ ^[0-9]+$ ]] && (( ms < minutes * 60000 )) && return 0
  log "no monitor and no use for $minutes min: stopping the desktop (services keep running)"
  "$HERE/desktop.sh" stop >> "$LOG" 2>&1
  awake=""   # desktop.sh stop released the wake lock; decide again
}
ensure_services() {
  local f name
  for f in "$SERVICES"/*.sh; do
    [[ -x $f ]] || continue
    "$f" status > /dev/null 2>&1 && continue
    name=$(basename "$f" .sh)
    log "starting service $name"
    "$f" start >> "$SERVICES/$name.log" 2>&1 < /dev/null
  done
}
ensure_requests() {   # request.py: the Dockstation app's way to ask (e.g. "start Linux")
  local pidfile="$STATE/request.pid"
  [[ -f $pidfile ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null && return
  log "starting the request listener for the app"
  setsid nohup python3 "$HERE/request.py" >> "$STATE/request.log" 2>&1 < /dev/null &
  echo $! > "$pidfile"
}
# Updates: whether there is a newer release, about once a day (after a successful check; at most
# hourly attempts while offline). Only the app's Touchpad screen shows it (update.py check).
update_check() {
  local now checked
  [[ -e $STATE/no-update-check ]] && return 0
  now=$(date +%s)
  checked=$(stat -c %Y "$STATE/update-checked" 2>/dev/null || echo 0)
  (( now - checked >= 86400 && now - update_tried >= 3600 && now - started_at >= 120 )) || return 0
  update_tried=$now
  setsid nohup python3 "$HERE/update.py" check >> "$STATE/update.log" 2>&1 < /dev/null &
}
start_update() {
  log "update requested"
  setsid nohup python3 "$HERE/update.py" apply >> "$STATE/update.log" 2>&1 < /dev/null &
}
ensure_stream() {   # the TV stream relay (stream.py); serves only TVs that know the stream key
  local pidfile="$STATE/stream.pid"
  [[ -f $pidfile ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null && return
  command -v adb > /dev/null || return   # not set up (pkg install android-tools)
  log "starting the TV stream relay"
  setsid nohup python3 "$HERE/stream.py" run >> "$STATE/stream.log" 2>&1 < /dev/null &
  echo $! > "$pidfile"
}

run() {
  echo $$ > "$PIDFILE"
  log "started (pid $$)"
  ensure_sshd_config
  [[ -p $FIFO ]] || { rm -f "$FIFO"; mkfifo -m 600 "$FIFO"; }
  exec 3<> "$FIFO"          # read-write: opening never blocks, and writers never see "no reader"
  local shown="" shown_stream="" missing=0 line undocked_since idle_checked=0 x11_profile_now="" revealed_at=0
  local casting="" update_tried=0 started_at
  started_at=$(date +%s)
  undocked_since=$(date +%s)   # until a monitor appears
  if "$HERE/cast.sh" status; then casting=1; x11_profile cast   # casting went on while restarted
  elif [[ -z $(external_display) ]]; then x11_profile phone; fi
  # Restarted ("restart", after an update) while Linux was on a monitor: keep it as it is (the
  # person may be on Android there) instead of showing Linux and the touchpad again.
  if [[ -f $STATE/restart-shown ]]; then
    read -r shown shown_stream < "$STATE/restart-shown"; rm -f "$STATE/restart-shown"
    shown_stream=${shown_stream//-/}
    if [[ -n $shown && $(external_display) == "$shown" ]]; then
      x11_profile_now=monitor; undocked_since=""; log "still on the monitor (display $shown)"
    else shown=""; shown_stream=""; fi
  fi
  while true; do
    ensure_sshd
    ensure_stream
    ensure_requests
    ensure_services
    local d; d=$(external_display)
    [[ -n $d ]] && missing=0
    if [[ -n $d && $d != "$shown" ]]; then
      shown_stream=""
      [[ -f $STATE/stream.display && $(< "$STATE/stream.display") == "$d" ]] && shown_stream=1
      log "monitor connected (display $d${shown_stream:+, TV stream}): starting desktop"
      [[ -n $casting ]] && stop_cast "stopped: a monitor was connected"
      "$HERE/desktop.sh" start >> "$LOG" 2>&1
      x11_profile monitor
      show_linux "$d"
      [[ -n $shown_stream ]] || reveal_pointer "$d"
      # No keyboard or mouse plugged in: the app opens the phone as touchpad and keyboard.
      [[ -n $shown_stream ]] || app touchpad
      shown=$d
      echo "$shown ${shown_stream:--}" > "$STATE/shown"
      undocked_since=""
    elif [[ -z $d && -n $shown ]] && (( ++missing >= 2 )); then
      # Gone for two polls: some USB-C hubs drop the video link for a moment and come back
      # (as a new display); that should not pause media or send the phone home.
      log "monitor disconnected: media paused, desktop keeps running"
      # Like unplugging headphones: pause whatever plays (MPRIS; Brave, video players).
      timeout 15 "$HERE/in-session.sh" "playerctl --all-players pause" > /dev/null 2>&1 || true
      # An unplugged monitor leaves Linux on the phone screen: go home. The TV stream's screen
      # closes Linux with it, and the phone may be in use: leave it alone.
      [[ -n $shown_stream ]] || app home
      x11_profile phone   # the phone screen is the only one left
      shown=""
      rm -f "$STATE/shown"
      missing=0
      undocked_since=$(date +%s)
    fi
    # Casting ended by itself (the TV switched off or another phone cast to it).
    if [[ -n $casting ]] && ! "$HERE/cast.sh" status; then
      stop_cast "ended (the TV left; see ~/.dockstation/cast.log)"; notify "Casting ended" ""
    fi
    update_wake_lock "$([[ -n $shown || -n $casting ]] && echo 1)"
    [[ -n $casting ]] || desktop_idle_check "$undocked_since"
    update_check
    if read -r -t "$POLL_SECONDS" -u 3 line; then
      case $line in
        android)
          # The TV's keyboard and mouse reach Linux only (XTest), so Android there could not be
          # used, nor switched back from.
          if [[ -n $shown_stream ]]; then log "switch to android: not available on the TV stream"
          else log "switch to android"; [[ -n $shown ]] && app android "$shown"; fi ;;
        linux)
          if [[ -n $shown ]]; then log "switch to linux"; show_linux "$shown"
          else   # no monitor: the phone's own screen ("Linux Desktop" tapped there)
            log "Linux on the phone screen"
            "$HERE/desktop.sh" start >> "$LOG" 2>&1
            x11_profile "$([[ -n $casting ]] && echo cast || echo phone)"
            app linux 0
            idle_checked=$(date +%s)   # just used: give it the full idle time
          fi ;;
        check) ;;   # stream.py: a TV connected or left, look at the displays now
        touchmode) toggle_touch_mode ;;
        cast) toggle_cast ;;
        cast\ *) read -r _ ip name <<< "$line"; toggle_cast "$ip" "$name" ;;
        update) start_update ;;
        reveal) [[ -n $shown && -z $shown_stream ]] && reveal_pointer "$shown" ;;   # the app took the mouse
        play\ *) read -r _ url start <<< "$line"; play_video "$url" "$start" ;;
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
  run) running && { echo "already running" >&2; exit 1; }; rm -f "$STATE/shown"; run ;;
  restart)
    # Only dockstationd and the app's request listener (both may have changed); it picks up the
    # monitor it was showing (~/.dockstation/shown) and a running cast.
    [[ -f $STATE/shown ]] && mv -f "$STATE/shown" "$STATE/restart-shown"
    running && kill "$(cat "$PIDFILE")"; rm -f "$PIDFILE"
    [[ -f $STATE/request.pid ]] && kill "$(cat "$STATE/request.pid")" 2>/dev/null; rm -f "$STATE/request.pid"
    sleep 1
    setsid nohup "$0" run > /dev/null 2>&1 < /dev/null &
    echo "dockstationd restarted" ;;
  stop)
    running && kill "$(cat "$PIDFILE")"; rm -f "$PIDFILE"
    [[ -f $STATE/stream.pid ]] && kill "$(cat "$STATE/stream.pid")" 2>/dev/null; rm -f "$STATE/stream.pid"
    [[ -f $STATE/request.pid ]] && kill "$(cat "$STATE/request.pid")" 2>/dev/null; rm -f "$STATE/request.pid"
    "$HERE/cast.sh" status && "$HERE/cast.sh" stop
    for f in "$SERVICES"/*.sh; do [[ -x $f ]] && "$f" stop > /dev/null 2>&1; done
    echo "dockstationd stopped" ;;
  status)
    if running; then echo "running (pid $(cat "$PIDFILE"))"; else echo "stopped"; fi
    tail -3 "$LOG" 2>/dev/null ;;
  *) echo "usage: $0 ensure|restart|run|stop|status" >&2; exit 2 ;;
esac
