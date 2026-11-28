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
  # One shared connection (multiplexing): fewer handshakes with the phone's sshd.
  DOCK_SSH_OPTS=(-i "$DOCK_KEY" -p "$DOCK_SSH_PORT" -o ConnectTimeout=30
                 -o StrictHostKeyChecking=accept-new -o ControlMaster=auto
                 -o "ControlPath=$HOME/.ssh/cm-dockstation-%C" -o ControlPersist=120
                 -o ServerAliveInterval=15)
  DOCK_SCP_OPTS=(-q -i "$DOCK_KEY" -P "$DOCK_SSH_PORT" -o StrictHostKeyChecking=accept-new
                 -o "ControlPath=$HOME/.ssh/cm-dockstation-%C")
}
