# Shared helpers for the android/*.sh scripts (sourced, not run).
#
# Environment overrides:
#   DOCKSTATION_SERIAL   adb serial to use (e.g. 192.168.1.23:41567 or a USB serial)
#   DOCKSTATION_SSH_KEY  SSH key for Termux (default ~/.ssh/dockstation_ed25519)

DOCK_KEY="${DOCKSTATION_SSH_KEY:-$HOME/.ssh/dockstation_ed25519}"
DOCK_HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

# adb serial of the phone (connects over Wi-Fi if needed); prints it.
dock_serial() {
  if [[ -n ${DOCKSTATION_SERIAL:-} ]]; then echo "$DOCKSTATION_SERIAL"; return; fi
  "$DOCK_HERE/connect.sh"
}

# Sets DOCK_SSH_HOST and DOCK_SSH_PORT for reaching Termux's sshd (port 8022 on the phone):
# directly over Wi-Fi when adb uses Wi-Fi, otherwise through an adb tunnel (USB).
dock_ssh_target() {
  local serial; serial=$(dock_serial)
  if [[ $serial =~ ^([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+):[0-9]+$ ]]; then
    DOCK_SSH_HOST=${BASH_REMATCH[1]}; DOCK_SSH_PORT=8022
  else
    adb -s "$serial" forward tcp:18022 tcp:8022 > /dev/null
    DOCK_SSH_HOST=127.0.0.1; DOCK_SSH_PORT=18022
  fi
  # One shared connection (multiplexing): fewer handshakes with the phone's sshd. Not on Windows
  # (Git Bash, MSYS, Cygwin): there the ssh that makes the shared connection cannot be reached
  # through its socket ("Failed to connect to new control master") and every command fails.
  local mux=(-o "ControlPath=$HOME/.ssh/cm-dockstation-%C")
  case $(uname -s) in MINGW*|MSYS*|CYGWIN*) mux=(-o ControlPath=none) ;; esac
  DOCK_SSH_OPTS=(-i "$DOCK_KEY" -p "$DOCK_SSH_PORT" -o ConnectTimeout=30
                 -o StrictHostKeyChecking=accept-new "${mux[@]}"
                 -o ServerAliveInterval=15)
  [[ ${mux[1]} == ControlPath=none ]] || DOCK_SSH_OPTS+=(-o ControlMaster=auto -o ControlPersist=120)
  DOCK_SCP_OPTS=(-q -i "$DOCK_KEY" -P "$DOCK_SSH_PORT" -o StrictHostKeyChecking=accept-new
                 "${mux[@]}")
}

# The version of everything (app, scripts, Linux setup): the app's versionName.
dock_version() {
  sed -n 's/.*android:versionName="\([^"]*\)".*/\1/p' "$DOCK_HERE/../app/AndroidManifest.xml" | head -1
}

# Puts what goes to ~/dockstation in Termux into <dir>/dockstation: the same for "termux.sh push"
# and for a release bundle (update.py installs that one on the phone).
dock_stage() {   # dir
  local d="$1/dockstation" root="$DOCK_HERE/.."
  mkdir -p "$d/apps"
  cp "$root"/termux/*.sh "$root"/termux/*.py "$root"/debian/tools/*.py "$d/"
  cp "$root/debian/provision.sh" "$d/debian-provision.sh"
  cp "$root/debian/dockstation-linux.sh" "$d/debian-dockstation-linux.sh"
  cp "$root/debian/gpu-turnip.sh" "$d/debian-gpu-turnip.sh"
  cp "$root/debian/cast/libs.txt" "$d/cast-libs.txt"
  cp "$root"/debian/apps/*.sh "$d/apps/"
  (cd "$root" && COPYFILE_DISABLE=1 tar --exclude build -cf - app tv) | (cd "$d" && tar -xf -)
  dock_version > "$d/VERSION"
  chmod +x "$d"/*.sh "$d"/*.py "$d/app/build.sh"
}
