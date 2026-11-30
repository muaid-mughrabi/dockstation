#!/bin/bash
# Install Brave from Brave's official APT repository (has arm64 builds) and make it work under
# proot. Runs INSIDE Debian as root. Env: LINUX_USER. Safe to re-run.
set -euo pipefail
LINUX_USER=${LINUX_USER:?}
export DEBIAN_FRONTEND=noninteractive
KEYRING=/usr/share/keyrings/brave-browser-archive-keyring.gpg

echo "== Brave repository"
apt-get install -y --no-install-recommends curl ca-certificates
curl -fsSLo "$KEYRING" https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
cat > /etc/apt/sources.list.d/brave-browser-release.sources <<EOF
Types: deb
URIs: https://brave-browser-apt-release.s3.brave.com/
Suites: stable
Components: main
Architectures: arm64
Signed-By: $KEYRING
EOF

echo "== Brave"
apt-get update
apt-get install -y brave-browser

echo "== proot launcher"
# --no-sandbox            proot cannot provide the namespaces/seccomp Chromium's sandbox needs
# --test-type             hides the "unsupported --no-sandbox" warning bar
# --disable-dev-shm-usage Android has no /dev/shm
# --password-store=basic  no system keyring here; Brave encrypts its own store
# The flags go into the browser binary's place itself, so that every way Brave starts gets them:
# the menu, app shortcuts Brave creates ("Install YouTube" → Exec=/opt/brave.com/brave/brave-browser
# without our flags: such an app then failed to start once Brave was closed), links from other
# programs. dpkg-divert keeps the real binary as brave.real, also across Brave updates.
if ! dpkg-divert --list /opt/brave.com/brave/brave | grep -q brave.real; then
  dpkg-divert --add --rename --divert /opt/brave.com/brave/brave.real /opt/brave.com/brave/brave
fi
# With the phone's GPU set up (debian/gpu-turnip.sh: /usr/local/bin/turnip), Brave draws through
# Vulkan on it: YouTube 1080p60 full screen went from 9 to 45 frames/s. Pages are still rasterized
# on the CPU: GPU rasterization through ANGLE/Vulkan on Turnip leaves a 1-pixel column of coloured
# garbage at the page's left edge. DOCKSTATION_NO_GPU=1 turns the GPU off; a GPU chosen by the
# caller (GALLIUM_DRIVER, e.g. the "gpu" or "turnip" commands) wins.
cat > /opt/brave.com/brave/brave <<'SH'
#!/bin/sh
# Dockstation (debian/apps/brave.sh): flags proot needs, for every way Brave is started.
# The real binary is brave.real (dpkg-divert).
gpu=
if [ -x /usr/local/bin/turnip ] && [ -z "${DOCKSTATION_NO_GPU:-}" ] && [ -z "${GALLIUM_DRIVER:-}" ]; then
  gpu=/usr/local/bin/turnip
  set -- --ignore-gpu-blocklist --use-angle=vulkan --disable-gpu-rasterization "$@"
fi
exec $gpu "$(dirname "$0")/brave.real" --no-sandbox --test-type --disable-dev-shm-usage \
  --password-store=basic "$@"
SH
chmod 755 /opt/brave.com/brave/brave
cat > /usr/local/bin/brave <<'SH'
#!/bin/sh
exec /usr/bin/brave-browser-stable "$@"   # flags: see /opt/brave.com/brave/brave
SH
chmod 755 /usr/local/bin/brave

# Menu entry that uses the launcher (overrides the packaged one by having the same file name).
HOME_DIR=$(getent passwd "$LINUX_USER" | cut -d: -f6)
APPS="$HOME_DIR/.local/share/applications"
mkdir -p "$APPS"
sed -E 's#^Exec=/usr/bin/brave-browser-stable#Exec=/usr/local/bin/brave#' \
  /usr/share/applications/brave-browser.desktop > "$APPS/brave-browser.desktop"

# Second entry without the phone's GPU, as a fallback (only differs once debian/gpu-turnip.sh ran).
rm -f "$APPS/brave-browser-gpu.desktop"   # earlier VirGL entry, replaced by the Turnip default
sed -E -e 's#^Exec=/usr/bin/brave-browser-stable#Exec=env DOCKSTATION_NO_GPU=1 /usr/local/bin/brave#' \
  -e 's#^Name=(.*)$#Name=\1 (no GPU)#' -e '/^Name\[/d' \
  /usr/share/applications/brave-browser.desktop > "$APPS/brave-browser-nogpu.desktop"

# Default browser for XFCE (the dock's web browser icon and links in other apps).
mkdir -p "$HOME_DIR/.config/xfce4"
HELPERS="$HOME_DIR/.config/xfce4/helpers.rc"
touch "$HELPERS"
sed -i '/^WebBrowser=/d' "$HELPERS"
echo "WebBrowser=custom-WebBrowser" >> "$HELPERS"
mkdir -p "$HOME_DIR/.local/share/xfce4/helpers"
cat > "$HOME_DIR/.local/share/xfce4/helpers/custom-WebBrowser.desktop" <<'INI'
[Desktop Entry]
NoDisplay=true
Version=1.0
Encoding=UTF-8
Type=X-XFCE-Helper
X-XFCE-Category=WebBrowser
X-XFCE-CommandsWithParameter=/usr/local/bin/brave "%s"
Icon=brave-browser
Name=Brave
X-XFCE-Commands=/usr/local/bin/brave
INI
chown -R "$LINUX_USER:$LINUX_USER" "$HOME_DIR/.local" "$HOME_DIR/.config"
sudo -u "$LINUX_USER" xdg-mime default brave-browser.desktop x-scheme-handler/http x-scheme-handler/https text/html 2>/dev/null || true

echo "== Brave $(dpkg-query -W -f='${Version}' brave-browser) installed"
