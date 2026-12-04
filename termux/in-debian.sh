#!/data/data/com.termux/files/usr/bin/bash
# Run a command in Debian as the desktop user (a login shell, without the desktop session).
# For always-on services (~/.dockstation/services) and scripts. Runs inside Termux.
#
#   in-debian.sh 'command ...'
#
# Uses ~/.dockstation/hostname as Linux's hostname if it exists (proot-distro's default is
# "localhost"); programs that name the machine after its hostname then show that name.
# Phone folders listed in ~/.dockstation/shared-folders appear in Linux (shared-folders.sh).
set -euo pipefail
STATE="$HOME/.dockstation"
LINUX_USER=$(cat "$STATE/linux-user" 2>/dev/null || echo user)
source "$(dirname "$0")/shared-folders.sh"
host=()
if h=$(cat "$STATE/hostname" 2>/dev/null) && [[ $h =~ ^[a-z0-9][a-z0-9-]{0,62}$ ]]; then
  host=(--hostname "$h")
fi
mapfile -t shares < <(shared_folders)
exec proot-distro login --isolated --shared-tmp --no-sysvipc --user "$LINUX_USER" "${host[@]}" \
  "${shares[@]}" debian -- bash -lc "$*"
