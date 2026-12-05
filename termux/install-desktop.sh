#!/data/data/com.termux/files/usr/bin/bash
# Install the Debian container and the XFCE desktop. Runs inside Termux; safe to re-run.
#
#   install-desktop.sh [linux-user]      (default user: $LINUX_USER or "user")
#
# Expects debian-provision.sh next to this script (android/termux.sh push copies it).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
LINUX_USER=${1:-${LINUX_USER:-user}}
CONTAINER=debian

# Termux packages: X server (from x11-repo), container tool, audio, GPU server, X helpers.
# -y, not `yes |`: with pipefail, `yes` dies of SIGPIPE once pkg is done and the script stops
# with 141. A config file changed on the phone is kept (confold), as no one is there to ask.
APT_YES=(-y -o Dpkg::Options::=--force-confold)
pkg install "${APT_YES[@]}" x11-repo
pkg install "${APT_YES[@]}" proot-distro pulseaudio termux-x11-nightly virglrenderer-android \
  xorg-xdpyinfo xdotool

if ! proot-distro list 2>&1 | sed "s/\x1b\[[0-9;]*[A-Za-z]//g" | grep -qw "$CONTAINER"; then
  proot-distro install -n "$CONTAINER" debian:stable
fi

LOCALE=$(getprop persist.sys.locale | tr '-' '_').UTF-8
[[ $LOCALE == *_* ]] || LOCALE=en_US.UTF-8

proot-distro login --isolated \
  -e LINUX_USER="$LINUX_USER" \
  -e TZ_NAME="$(getprop persist.sys.timezone)" \
  -e LOCALE="$LOCALE" \
  "$CONTAINER" -- bash -s < "$HERE/debian-provision.sh"

# Switching between Linux and Android (dock button, Ctrl+Alt+A, "dockstation" command).
proot-distro login --isolated -e LINUX_USER="$LINUX_USER" \
  "$CONTAINER" -- bash -s < "$HERE/debian-dockstation-linux.sh"

mkdir -p "$HOME/.dockstation"
echo "$LINUX_USER" > "$HOME/.dockstation/linux-user"
# Linux's home folder for Android apps: Termux shows its home in Android's Files app (sidebar
# "Termux"), and its provider follows this link (browse, open, edit; its search skips it).
[[ -e $HOME/Linux ]] || ln -s "$PREFIX/var/lib/proot-distro/containers/$CONTAINER/rootfs/home/$LINUX_USER" "$HOME/Linux"
echo "Desktop installed for user '$LINUX_USER'. Start it with: ~/dockstation/desktop.sh start"
