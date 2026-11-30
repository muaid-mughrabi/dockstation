#!/bin/bash
# Install Blender (Debian's package) and start it on the phone's GPU. Runs INSIDE Debian as root.
# Safe to re-run. Needs debian/gpu-turnip.sh first: without the GPU, Debian's software OpenGL
# (llvmpipe) dies here with "Illegal instruction", so Blender cannot even open its window.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "== Blender"
apt-get install -y --no-install-recommends blender

echo "== GPU launcher"
# /usr/local/bin comes before /usr/bin in PATH, so the menu entry (Exec=blender %f), the terminal
# and file associations all start this.
cat > /usr/local/bin/blender <<'SH'
#!/bin/sh
# Dockstation (debian/apps/blender.sh): Blender on the phone's GPU (debian/gpu-turnip.sh).
if [ -x /usr/local/bin/turnip ] && [ -z "${DOCKSTATION_NO_GPU:-}" ]; then
  exec /usr/local/bin/turnip /usr/bin/blender "$@"
fi
exec /usr/bin/blender "$@"
SH
chmod 755 /usr/local/bin/blender
[ -x /usr/local/bin/turnip ] || echo "Note: no GPU set up (debian/gpu-turnip.sh); Blender may not start."
echo "== Blender $(dpkg-query -W -f='${Version}' blender) installed"
