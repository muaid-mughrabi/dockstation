#!/usr/bin/env bash
# Talk to Termux on the phone over SSH (Termux's sshd, port 8022).
#
#   android/termux.sh push          copy termux/*.sh and debian/provision.sh to ~/pocket-desktop/
#   android/termux.sh [command...]  run a command in Termux (no command = interactive shell)
#
# Needs: sshd running in Termux and ~/.ssh/pocket_desktop_ed25519 authorised there
# (see docs/setup-log.md, "SSH into Termux").
set -euo pipefail
cd "$(dirname "$0")"
KEY="${POCKET_SSH_KEY:-$HOME/.ssh/pocket_desktop_ed25519}"
HOST=$(./connect.sh); HOST=${HOST%:*}          # phone IP from the adb endpoint
SSH_OPTS=(-i "$KEY" -p 8022 -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)

if [[ "${1:-}" == push ]]; then
  ssh "${SSH_OPTS[@]}" "$HOST" 'mkdir -p ~/pocket-desktop'
  scp -q -i "$KEY" -P 8022 ../termux/*.sh "$HOST":pocket-desktop/
  scp -q -i "$KEY" -P 8022 ../debian/provision.sh "$HOST":pocket-desktop/debian-provision.sh
  scp -q -i "$KEY" -P 8022 ../debian/tools/*.py "$HOST":pocket-desktop/
  ssh "${SSH_OPTS[@]}" "$HOST" 'chmod +x ~/pocket-desktop/*.sh && ls ~/pocket-desktop'
else
  exec ssh "${SSH_OPTS[@]}" "$HOST" "$@"
fi
