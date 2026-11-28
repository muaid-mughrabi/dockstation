#!/bin/bash
# Install Visual Studio Code (Microsoft's arm64 build) and make it work under proot.
# Runs INSIDE Debian as root. Env: LINUX_USER. Safe to re-run.
set -euo pipefail
LINUX_USER=${LINUX_USER:?}
export DEBIAN_FRONTEND=noninteractive
KEYRING=/usr/share/keyrings/microsoft.gpg

echo "== Microsoft repository"
apt-get install -y --no-install-recommends curl gnupg ca-certificates
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o "$KEYRING"
cat > /etc/apt/sources.list.d/vscode.sources <<EOF
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: arm64
Signed-By: $KEYRING
EOF
# The package would otherwise add its own copy of the repository (duplicate source warnings).
echo "code code/add-microsoft-repo boolean false" | debconf-set-selections

echo "== VS Code"
apt-get update
apt-get install -y code git

echo "== proot launcher"
# --no-sandbox            proot cannot provide the namespaces Chromium/Electron's sandbox needs
# --password-store=basic  no system keyring here; VS Code keeps its secrets in its own store
cat > /usr/local/bin/code <<'SH'
#!/bin/sh
exec /usr/bin/code --no-sandbox --password-store=basic "$@"
SH
chmod 755 /usr/local/bin/code

HOME_DIR=$(getent passwd "$LINUX_USER" | cut -d: -f6)
APPS="$HOME_DIR/.local/share/applications"
mkdir -p "$APPS"
for f in code.desktop code-url-handler.desktop; do
  [[ -f /usr/share/applications/$f ]] || continue
  sed -E 's#/usr/share/code/code#/usr/local/bin/code#g' "/usr/share/applications/$f" > "$APPS/$f"
done
chown -R "$LINUX_USER:$LINUX_USER" "$HOME_DIR/.local"
echo "== VS Code $(dpkg-query -W -f='${Version}' code) installed"
