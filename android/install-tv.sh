#!/usr/bin/env bash
# Set up the TV stream: the Linux desktop on an Android TV / Google TV over the home network, at
# the resolution the TV asks for (Miracast lets the TV choose, often far too low). Keyboard and
# mouse plug into the TV. Run on the computer; phone and TV on the same Wi-Fi.
#
#   android/install-tv.sh [tv-adb-serial]
#
# Needs: the phone set up (AGENTS.md steps 1-9) with the app build tools in Termux (step 7,
# "build from source"); the TV with Developer options > Wireless debugging on and paired with this
# computer (adb pair <tv-ip>:<port>), or USB/network debugging.
#
# Environment:
#   DOCKSTATION_TV_SERIAL   the TV's adb serial (default: the attached device that is a TV)
#   DOCKSTATION_PAIR        "<port> <code>" from the phone's "Pair device with pairing code" dialog,
#                           instead of being asked
#   DOCKSTATION_TV_SIZE     stream size, default 1920x1080 (a 4K TV upscales it 2:1, sharp)
#
# What it does:
#   1. Termux: installs adb and pairs it with the phone's own Wireless debugging, once. That is how
#      the phone starts the stream (Android's shell user may create the virtual screen; apps may not).
#   2. Debian: updates the input receiver; restarts dockstationd (it runs the stream relay).
#   3. Builds the TV app (tv/) on the phone and installs it on the TV.
#   4. Gives the TV app the stream key and the phone's address, and opens it.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
PHONE=$(dock_serial)
dock_ssh_target
t() { ./termux.sh "$@"; }
is_tv() { [[ $(adb -s "$1" shell getprop ro.build.characteristics < /dev/null 2>/dev/null) == *tv* ]]; }

TV=${1:-${DOCKSTATION_TV_SERIAL:-}}
if [[ -z $TV ]]; then
  for s in $(adb devices | awk 'NR>1 && $2=="device" {print $1}'); do
    if is_tv "$s"; then TV=$s; break; fi
  done
fi
[[ -n $TV ]] || {
  echo "No TV in 'adb devices'. On the TV: Developer options > Wireless debugging > Pair device" \
       "with pairing code, then: adb pair <tv-ip>:<port>   (or pass the TV's serial)" >&2
  exit 1
}
size=${DOCKSTATION_TV_SIZE:-1920x1080}
[[ $size =~ ^([0-9]+)x([0-9]+)$ ]] || { echo "DOCKSTATION_TV_SIZE must look like 1920x1080" >&2; exit 1; }
width=${BASH_REMATCH[1]}; height=${BASH_REMATCH[2]}
echo "Phone: $PHONE"
echo "TV:    $TV ($(adb -s "$TV" shell getprop ro.product.model < /dev/null))"

echo "== 1. Termux: adb, paired with the phone itself"
t push > /dev/null
t 'command -v adb > /dev/null || yes | pkg install -y android-tools > /dev/null 2>&1; adb version | head -1'
if ! t '~/dockstation/stream.py check' > /dev/null 2>&1; then
  if [[ -n ${DOCKSTATION_PAIR:-} ]]; then
    read -r port code <<< "$DOCKSTATION_PAIR"
  else
    echo "On the phone: Settings > Developer options > Wireless debugging (on) >"
    echo "  Pair device with pairing code. It shows an address like 192.168.1.5:41234 and a code."
    read -rp "Port (the number after the colon): " port
    read -rp "Six-digit code: " code
  fi
  [[ $port =~ ^[0-9]+$ && $code =~ ^[0-9]{6}$ ]] || { echo "Port or code not valid" >&2; exit 1; }
  t "adb pair 127.0.0.1:$port $code"
fi
t '~/dockstation/stream.py check'

echo "== 2. Debian input receiver, dockstationd"
t 'proot-distro login --isolated -e LINUX_USER="$(cat ~/.dockstation/linux-user)" debian -- bash -s \
     < ~/dockstation/debian-dockstation-linux.sh > /dev/null'
# Restart the receiver only if the desktop is running (it starts with the desktop otherwise).
t 'p=~/.dockstation/input.pid; if [[ -f $p ]] && kill -0 "$(cat $p)" 2>/dev/null; then
     kill -- -"$(cat $p)" 2>/dev/null || kill "$(cat $p)"; rm -f $p; ~/dockstation/desktop.sh start > /dev/null; fi'
t '~/dockstation/dockstationd.sh stop > /dev/null; ~/dockstation/dockstationd.sh ensure; sleep 4
   ~/dockstation/dockstationd.sh status | head -1; tail -2 ~/.dockstation/stream.log'

echo "== 3. TV app"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
t 'cd ~/dockstation/app && ./build.sh ~/dockstation/tv dockstation-tv 2>&1 | grep -vE "^Note:" | tail -1'
scp "${DOCK_SCP_OPTS[@]}" "$DOCK_SSH_HOST":dockstation/tv/build/dockstation-tv.apk "$tmp/"
adb -s "$TV" install -r "$tmp/dockstation-tv.apk"

echo "== 4. Pair the TV app with the phone"
key=$(t '~/dockstation/stream.py key')
ip=$(adb -s "$PHONE" shell ip -4 -o addr show wlan0 < /dev/null | awk '{print $4}' | cut -d/ -f1 | head -1)
adb -s "$TV" shell am start -n app.dockstation.tv/.ScreenActivity \
  --es key "$key" ${ip:+--es host "$ip"} --ei width "$width" --ei height "$height" > /dev/null
echo "Done. 'Dockstation Screen' is open on the TV (also in its app list). Plug a keyboard and"
echo "mouse into the TV. The TV remote's Back button leaves; the phone stays usable meanwhile."
