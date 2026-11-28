#!/bin/bash
# Provision the Debian container with the XFCE desktop. Runs INSIDE Debian as root.
# Called by termux/install-desktop.sh; safe to re-run.
#
# Env: LINUX_USER (desktop user name), TZ_NAME (e.g. Europe/Berlin), LOCALE (e.g. en_US.UTF-8)
set -euo pipefail
LINUX_USER=${LINUX_USER:?}
TZ_NAME=${TZ_NAME:-UTC}
LOCALE=${LOCALE:-en_US.UTF-8}
export DEBIAN_FRONTEND=noninteractive

echo "== apt update/upgrade"
apt-get update
apt-get -y upgrade

echo "== base system"
apt-get install -y --no-install-recommends \
  sudo locales tzdata ca-certificates curl wget gnupg less nano bash-completion \
  dbus dbus-x11 at-spi2-core xdg-utils xdg-user-dirs

echo "== XFCE desktop"
# --no-install-recommends keeps out a full Xorg server, display manager, power manager, etc.
# that make no sense under proot.
apt-get install -y --no-install-recommends \
  xfce4 xfce4-terminal xfce4-whiskermenu-plugin xfce4-notifyd xfce4-screenshooter \
  xfce4-taskmanager thunar-archive-plugin mousepad ristretto \
  greybird-gtk-theme elementary-xfce-icon-theme adwaita-icon-theme desktop-base \
  fonts-noto-core fonts-noto-color-emoji fonts-dejavu-core fonts-liberation2

echo "== OpenGL (Mesa)"
# xfwm4's compositor aborts at start-up if libGL.so.1 is missing; apps want it too.
apt-get install -y --no-install-recommends libgl1 libegl1 libgl1-mesa-dri mesa-utils
# Termux:X11 advertises DRI3, but Mesa hangs trying to use it from inside proot, and every GTK
# app that probes OpenGL hangs with it (the XFCE session never finishes starting).
# Without DRI3, Mesa renders in software (llvmpipe) and works.
grep -q '^LIBGL_DRI3_DISABLE=' /etc/environment || echo 'LIBGL_DRI3_DISABLE=1' >> /etc/environment
grep -q '^NO_AT_BRIDGE=' /etc/environment || echo 'NO_AT_BRIDGE=1' >> /etc/environment

echo "== GPU opt-in command"
# Termux runs virgl_test_server_android (Adreno via Android's GL driver). Heavy 3D runs 3-7x
# faster through it, but light drawing is slower (frames are copied back), so it is per app:
#   gpu <command>
cat > /usr/local/bin/gpu <<'SH'
#!/bin/sh
# Run a program with OpenGL on the phone's GPU (VirGL). Needs the desktop's VirGL server.
[ -S /tmp/.virgl_test ] || echo "gpu: VirGL server not running; using software rendering" >&2
GALLIUM_DRIVER=virpipe exec "$@"
SH
chmod 755 /usr/local/bin/gpu

echo "== D-Bus session bus under proot"
# proot fakes the user id, but the kernel reports the real Android uid on the socket, so the
# default EXTERNAL auth never matches: panel plugins, xfconf and settings silently fail.
# Clients also show up with the real Android uid, which the bus rejects as "another user"
# right after authenticating (GLib apps then report "The connection is closed").
# The session socket lives in Termux's private tmp dir, so only Termux can reach it anyway.
cat > /etc/dbus-1/session-local.conf <<'XML'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <auth>EXTERNAL</auth>
  <auth>ANONYMOUS</auth>
  <allow_anonymous/>
  <policy context="default">
    <allow user="*"/>
  </policy>
</busconfig>
XML

echo "== locale ($LOCALE) and timezone ($TZ_NAME)"
sed -i "s/^# *\(${LOCALE//./\\.} \)/\1/" /etc/locale.gen
locale-gen
update-locale LANG="$LOCALE"
ln -sf "/usr/share/zoneinfo/$TZ_NAME" /etc/localtime
echo "$TZ_NAME" > /etc/timezone

echo "== user $LINUX_USER"
id "$LINUX_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo "$LINUX_USER"
echo "$LINUX_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$LINUX_USER"
chmod 440 "/etc/sudoers.d/$LINUX_USER"

# Start with XFCE's default panel layout instead of the first-run "which panel?" dialog.
HOME_DIR=$(getent passwd "$LINUX_USER" | cut -d: -f6)
XFCONF="$HOME_DIR/.config/xfce4/xfconf/xfce-perchannel-xml"
mkdir -p "$XFCONF"
[[ -f $XFCONF/xfce4-panel.xml ]] || cp /etc/xdg/xfce4/panel/default.xml "$XFCONF/xfce4-panel.xml"
# Window manager: keep compositing, but sync redraws via XPresent instead of OpenGL, so a
# GL problem can never take the window manager down (clicks stop working without it).
if [[ ! -f $XFCONF/xfwm4.xml ]]; then
  cat > "$XFCONF/xfwm4.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="vblank_mode" type="string" value="xpresent"/>
  </property>
</channel>
XML
fi
# One cursor theme everywhere. Without it GTK apps (panel) use Adwaita while the desktop
# background uses the old X11 cursor, so the pointer changes shape between them.
apt-get install -y --no-install-recommends x11-xserver-utils
mkdir -p "$HOME_DIR/.icons/default" "$HOME_DIR/.config/autostart"
printf '[Icon Theme]\nInherits=Adwaita\n' > "$HOME_DIR/.icons/default/index.theme"
[[ -f $XFCONF/xsettings.xml ]] || cat > "$XFCONF/xsettings.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Gtk" type="empty">
    <property name="CursorThemeName" type="string" value="Adwaita"/>
    <property name="CursorThemeSize" type="int" value="24"/>
  </property>
</channel>
XML
cat > "$HOME_DIR/.config/autostart/root-cursor.desktop" <<'INI'
[Desktop Entry]
Type=Application
Name=Root window cursor
Exec=xsetroot -cursor_name left_ptr
NoDisplay=true
INI
sudo -u "$LINUX_USER" xdg-user-dirs-update 2>/dev/null || true
chown -R "$LINUX_USER:$LINUX_USER" "$HOME_DIR"

apt-get clean
echo "== provision done"
