#!/usr/bin/env bash
# First contact with Termux: install and start its SSH server and authorise the Dockstation key,
# by typing one command into the Termux app on the phone (adb cannot run commands as Termux).
# After this, everything else goes over SSH (android/termux.sh).
#
#   android/bootstrap-termux.sh
#
# Before running: Termux is installed and has been opened once (first start unpacks its base
# system — wait for the "$" prompt). The phone must be unlocked; don't touch it for ~1 minute.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
SERIAL=$(dock_serial)
s() { adb -s "$SERIAL" shell "$@"; }

[[ -f $DOCK_KEY ]] || ssh-keygen -q -t ed25519 -N '' -C dockstation -f "$DOCK_KEY"
pub=$(cat "$DOCK_KEY.pub")
body=$(awk '{print $2}' "$DOCK_KEY.pub")

# No single quotes inside: the text goes through "adb shell input text '<...>'".
cmd="yes | pkg install openssh && mkdir -p ~/.ssh && chmod 700 ~/.ssh && (grep -qF $body ~/.ssh/authorized_keys 2>/dev/null || echo $pub >> ~/.ssh/authorized_keys) && chmod 600 ~/.ssh/authorized_keys && (pgrep -x sshd >/dev/null || sshd) && echo DOCKSTATION-SSH-READY"

s am start -n com.termux/.app.TermuxActivity > /dev/null
sleep 3
s input -d 0 text "'${cmd// /%s}'"
s input -d 0 keyevent 66

dock_ssh_target
echo "Waiting for Termux's SSH server (installing openssh can take a minute)..." >&2
for _ in $(seq 1 60); do
  if ssh "${DOCK_SSH_OPTS[@]}" -o ConnectTimeout=5 -o BatchMode=yes "$DOCK_SSH_HOST" 'echo ok' 2>/dev/null | grep -q ok; then
    s input -d 0 keyevent 3   # back to the home screen
    echo "Termux SSH ready ($DOCK_SSH_HOST:$DOCK_SSH_PORT)"
    exit 0
  fi
  sleep 3
done
echo "Termux did not come up on SSH. Look at the Termux screen on the phone for errors." >&2
exit 1
