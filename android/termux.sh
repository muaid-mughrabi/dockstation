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
  dock_stage "$stage"
  (cd "$stage" && COPYFILE_DISABLE=1 tar -cf - dockstation) \
    | r 'rm -rf ~/dockstation/app ~/dockstation/tv && tar -xmf - -C ~ 2>/dev/null; ls ~/dockstation'
else
  exec ssh "${DOCK_SSH_OPTS[@]}" "$DOCK_SSH_HOST" "$@"
fi
