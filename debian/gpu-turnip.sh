#!/bin/bash
# The phone's GPU for Linux programs, without root: builds Mesa with Turnip (Vulkan driver for
# Adreno) talking to Android's GPU interface (KGSL, /dev/kgsl-3d0) and Zink (OpenGL on Vulkan),
# installs it to /opt/mesa-kgsl and the launcher /usr/local/bin/turnip.
# Debian's own Mesa only knows /dev/dri, which Android does not give apps; Termux's Mesa knows KGSL
# but is built for Android's C library. Debian's Mesa stays untouched.
# Runs as root inside Debian; ~30 min on the phone.   Use: turnip <program>
set -euo pipefail
V=26.0.6
SHA=1d3c3b8a8363b8cc354175bb4a684ad8b035211cc1d6fa17aeb9b9623c513f89   # docs.mesa3d.org/relnotes/26.0.6
M=/opt/mesa-kgsl
if [ ! -f $M/lib/aarch64-linux-gnu/libvulkan_freedreno.so ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get install -y --no-install-recommends build-essential meson ninja-build pkg-config \
    python3-mako python3-yaml python3-packaging glslang-tools libdrm-dev libx11-dev libxext-dev \
    libxfixes-dev libxcb1-dev libxcb-dri2-0-dev libxcb-dri3-dev libxcb-present-dev libxcb-sync-dev \
    libxcb-randr0-dev libxcb-shm0-dev libxcb-glx0-dev libxcb-xfixes0-dev libxshmfence-dev \
    libxxf86vm-dev libxrandr-dev libx11-xcb-dev flex bison libexpat1-dev zlib1g-dev libzstd-dev \
    libelf-dev libglvnd-dev libvulkan-dev libxml2-dev curl xz-utils ca-certificates vulkan-tools mesa-utils
  mkdir -p /opt/src && cd /opt/src
  [ -f mesa-$V.tar.xz ] || curl -fL -o mesa-$V.tar.xz https://archive.mesa3d.org/mesa-$V.tar.xz
  echo "$SHA  mesa-$V.tar.xz" | sha256sum -c -
  rm -rf mesa-$V && tar xf mesa-$V.tar.xz && cd mesa-$V
  meson setup build -Dprefix=$M -Dbuildtype=release \
    -Dplatforms=x11 -Dgallium-drivers=zink -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl \
    -Dglx=dri -Dglvnd=enabled -Degl=enabled -Dgles1=disabled -Dgles2=enabled -Dllvm=disabled \
    -Dgbm=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dvideo-codecs= \
    -Dzstd=enabled -Dbuild-tests=false
  ninja -C build && ninja -C build install
  cd /opt/src && rm -rf mesa-$V
fi
cat > /usr/local/bin/turnip <<'SH'
#!/bin/sh
# Run a program on the phone's GPU: Mesa with Turnip for Android's KGSL (/opt/mesa-kgsl).
M=/opt/mesa-kgsl
export VK_ICD_FILENAMES=$M/share/vulkan/icd.d/freedreno_icd.aarch64.json
export LD_LIBRARY_PATH=$M/lib/aarch64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export __GLX_VENDOR_LIBRARY_NAME=mesa
export __EGL_VENDOR_LIBRARY_FILENAMES=$M/share/glvnd/egl_vendor.d/50_mesa.json
export MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink
exec "$@"
SH
chmod 755 /usr/local/bin/turnip
echo "GPU ready: turnip glxinfo -B"
