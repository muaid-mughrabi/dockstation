#!/usr/bin/env bash
# Talk to Termux on the phone over SSH (Termux's sshd, port 8022).
#
#   android/termux.sh push          copy the Termux/Debian scripts and the app source to ~/dockstation/
#   android/termux.sh [command...]  run a command in Termux (no command = interactive shell)
#
# Needs: sshd running in Termux and ~/.ssh/dockstation_ed25519 authorised there
# (see docs/setup-log.md, "SSH into Termux").
set -euo pipefail
cd "$(dirname "$0")"
KEY="${DOCKSTATION_SSH_KEY:-$HOME/.ssh/dockstation_ed25519}"
HOST=$(./connect.sh); HOST=${HOST%:*}          # phone IP from the adb endpoint
# One shared connection (multiplexing): the phone's sshd is sometimes slow to answer a new
# handshake, and "push" would otherwise open several in a row.
SSH_OPTS=(-i "$KEY" -p 8022 -o ConnectTimeout=30 -o StrictHostKeyChecking=accept-new
          -o ControlMaster=auto -o "ControlPath=$HOME/.ssh/cm-dockstation-%C" -o ControlPersist=120
          -o ServerAliveInterval=15)
r() { ssh "${SSH_OPTS[@]}" "$HOST" "$@"; }

if [[ "${1:-}" == push ]]; then
  # Everything in one tar stream over the shared connection.
  stage=$(mktemp -d)
  trap 'rm -rf "$stage"' EXIT
  mkdir -p "$stage/dockstation"
  cp ../termux/*.sh ../debian/tools/*.py "$stage/dockstation/"
  cp ../debian/provision.sh "$stage/dockstation/debian-provision.sh"
  cp ../debian/dockstation-linux.sh "$stage/dockstation/debian-dockstation-linux.sh"
  (cd .. && COPYFILE_DISABLE=1 tar --no-xattrs --exclude build -cf - app) | (cd "$stage/dockstation" && tar -xf -)
  (cd "$stage" && COPYFILE_DISABLE=1 tar --no-xattrs -cf - dockstation) \
    | r 'rm -rf ~/dockstation/app && tar -xmf - -C ~ && chmod +x ~/dockstation/*.sh ~/dockstation/app/build.sh && ls ~/dockstation'
else
  exec ssh "${SSH_OPTS[@]}" "$HOST" "$@"
fi
