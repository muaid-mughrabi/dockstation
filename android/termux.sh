#!/usr/bin/env bash
# Talk to Termux on the phone over SSH (Termux's sshd, port 8022; over Wi-Fi or an adb tunnel).
#
#   android/termux.sh push          copy the Termux/Debian scripts and the app source to ~/dockstation/
#   android/termux.sh [command...]  run a command in Termux (no command = interactive shell)
#
# Needs sshd running in Termux with the Dockstation key authorised: android/bootstrap-termux.sh.
set -euo pipefail
cd "$(dirname "$0")"
source ./lib.sh
dock_ssh_target
r() { ssh "${DOCK_SSH_OPTS[@]}" "$DOCK_SSH_HOST" "$@"; }

if [[ "${1:-}" == push ]]; then
  # Everything in one tar stream over the shared connection.
  stage=$(mktemp -d)
  trap 'rm -rf "$stage"' EXIT
  mkdir -p "$stage/dockstation"
  cp ../termux/*.sh ../termux/*.py ../debian/tools/*.py "$stage/dockstation/"
  cp ../debian/provision.sh "$stage/dockstation/debian-provision.sh"
  cp ../debian/dockstation-linux.sh "$stage/dockstation/debian-dockstation-linux.sh"
  cp ../debian/gpu-turnip.sh "$stage/dockstation/debian-gpu-turnip.sh"
  mkdir -p "$stage/dockstation/apps" && cp ../debian/apps/*.sh "$stage/dockstation/apps/"
  (cd .. && COPYFILE_DISABLE=1 tar --exclude build -cf - app tv) | (cd "$stage/dockstation" && tar -xf -)
  (cd "$stage" && COPYFILE_DISABLE=1 tar -cf - dockstation) \
    | r 'rm -rf ~/dockstation/app ~/dockstation/tv && tar -xmf - -C ~ 2>/dev/null; chmod +x ~/dockstation/*.sh ~/dockstation/*.py ~/dockstation/app/build.sh && ls ~/dockstation'
else
  exec ssh "${DOCK_SSH_OPTS[@]}" "$DOCK_SSH_HOST" "$@"
fi
