#!/usr/bin/env bash
# Talk to Termux on the phone over SSH (Termux's sshd, port 8022).
#
#   android/termux.sh push          copy termux/*.sh and debian/provision.sh to ~/dockstation/
#   android/termux.sh [command...]  run a command in Termux (no command = interactive shell)
#
# Needs: sshd running in Termux and ~/.ssh/dockstation_ed25519 authorised there
# (see docs/setup-log.md, "SSH into Termux").
set -euo pipefail
cd "$(dirname "$0")"
KEY="${POCKET_SSH_KEY:-$HOME/.ssh/dockstation_ed25519}"
HOST=$(./connect.sh); HOST=${HOST%:*}          # phone IP from the adb endpoint
SSH_OPTS=(-i "$KEY" -p 8022 -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)

if [[ "${1:-}" == push ]]; then
  ssh "${SSH_OPTS[@]}" "$HOST" 'mkdir -p ~/dockstation'
  scp -q -i "$KEY" -P 8022 ../termux/*.sh "$HOST":dockstation/
  scp -q -i "$KEY" -P 8022 ../debian/provision.sh "$HOST":dockstation/debian-provision.sh
  scp -q -i "$KEY" -P 8022 ../debian/dockstation-linux.sh "$HOST":dockstation/debian-dockstation-linux.sh
  scp -q -i "$KEY" -P 8022 ../debian/tools/*.py "$HOST":dockstation/
  ssh "${SSH_OPTS[@]}" "$HOST" 'rm -rf ~/dockstation/app && mkdir -p ~/dockstation/app'
  (cd .. && COPYFILE_DISABLE=1 tar --no-xattrs --exclude build -cf - app) | ssh "${SSH_OPTS[@]}" "$HOST" 'tar -xf - -C ~/dockstation' 
  ssh "${SSH_OPTS[@]}" "$HOST" 'chmod +x ~/dockstation/*.sh && ls ~/dockstation'
else
  exec ssh "${SSH_OPTS[@]}" "$HOST" "$@"
fi
