#!/usr/bin/env bash
# Builds dockstation-cast-sender (Cast to TV, termux/cast.sh) on a computer with Docker, and with
# --install copies it into the phone's Debian (/usr/local/bin) through android/termux.sh.
#
#   debian/cast/build.sh [--install]
#
# What it is: Google's Open Screen "cast_sender" (BSD licence, https://chromium.googlesource.com/openscreen),
# pinned below, with openscreen-live.patch: live input instead of a file ("live:xshm::0" = X display
# :0 through MIT-SHM 1.2, or any FFmpeg device like "live:x11grab::0"; CAST_AUDIO=
# "live:pulse:tv.monitor"), read on a thread of its own; settings by environment: CAST_THREADS
# (encoder threads), CAST_DELAY_MS (receiver buffer), CAST_SIZE (WxH), CAST_FPS.
# Linked against Debian 13's FFmpeg, libvpx, Opus, XCB and libyuv (--install installs them).
#
# Why Docker: Chromium's build tools exist for x86-64 Linux hosts, not for an arm64 phone, so an
# x86-64 container cross-compiles for arm64 against a Debian 13 arm64 sysroot made in an arm64
# container (Docker Desktop runs both; on an arm64 Mac through emulation). First run: ~3 GB of
# sources and toolchains in the Docker volume "dockstation-cast" (kept for rebuilds), 20-40 min.
set -euo pipefail
cd "$(dirname "$0")"
OPENSCREEN=08e4b539427fe2ad9259dda1d31507f3762f2383
VOLUME=dockstation-cast
OUT=out
mkdir -p "$OUT"
docker volume create "$VOLUME" > /dev/null
source_stamp() { { echo "$OPENSCREEN"; cat openscreen-live.patch; } | shasum -a 256 | cut -d' ' -f1; }

echo "== Debian 13 arm64 sysroot"
docker run --rm --platform linux/arm64 -v "$VOLUME":/work debian:trixie bash -euc '
  [ -f /work/sysroot/.done-3 ] && exit 0
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends libc6-dev libgcc-14-dev \
    linux-libc-dev libavcodec-dev libavformat-dev libavdevice-dev libavutil-dev libswresample-dev \
    libswscale-dev libvpx-dev libopus-dev libxcb1-dev libxcb-shm0-dev libxcb-xfixes0-dev libyuv-dev > /dev/null
  rm -rf /work/sysroot; mkdir -p /work/sysroot/usr/lib
  cp -a /usr/include /work/sysroot/usr/
  cp -a /usr/lib/aarch64-linux-gnu /usr/lib/gcc /usr/lib/linux /work/sysroot/usr/lib/
  cd /work/sysroot && ln -s usr/lib lib
  ln -s aarch64-linux-gnu/ld-linux-aarch64.so.1 usr/lib/ld-linux-aarch64.so.1
  cd usr/lib/aarch64-linux-gnu   # alternatives links point to /etc/alternatives: point them inside
  for l in liblapack.so.3 libblas.so.3; do
    t=$(ls -d lapack/$l blas/$l 2> /dev/null | head -1); [ -n "$t" ] && ln -sfn "$t" $l
  done
  touch /work/sysroot/.done-3'

echo "== Open Screen $OPENSCREEN + patch, cross-compiled for arm64"
docker run --rm --platform linux/amd64 -v "$VOLUME":/work -v "$PWD":/src debian:trixie bash -euc '
  export DEBIAN_FRONTEND=noninteractive DEPOT_TOOLS_METRICS=0
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends git python3 curl ca-certificates xz-utils libc6-dev \
    lsb-release file > /dev/null
  git config --global --add safe.directory "*"
  cd /work
  [ -d depot_tools ] || git clone -q --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git
  export PATH=/work/depot_tools:$PATH
  mkdir -p os && cd os
  [ -f .gclient ] || gclient config https://chromium.googlesource.com/openscreen > /dev/null
  [ "$(git -C openscreen rev-parse HEAD 2> /dev/null)" = "'"$OPENSCREEN"'" ] ||
    gclient sync --no-history -j8 --revision openscreen@'"$OPENSCREEN"' > /work/sync.log 2>&1 ||
    { tail -30 /work/sync.log; exit 1; }
  cd openscreen
  git checkout -q -- cast && git apply /src/openscreen-live.patch
  gn gen out/arm64 --args="is_debug=false use_glib=false target_os=\"linux\" target_cpu=\"arm64\"
    target_sysroot=\"/work/sysroot\" have_ffmpeg=true have_libopus=true have_libvpx=true
    ffmpeg_libs=[\"avcodec\",\"avformat\",\"avutil\",\"swresample\",\"swscale\",\"avdevice\",
      \"xcb\",\"xcb-shm\",\"xcb-xfixes\",\"yuv\"]" > /dev/null
  autoninja -C out/arm64 cast_sender | tail -1
  cp out/arm64/cast_sender /src/'"$OUT"'/dockstation-cast-sender
  file /src/'"$OUT"'/dockstation-cast-sender | cut -d, -f1-2'
# What it was built from (android/release.sh refuses a sender older than the patch).
source_stamp > "$OUT/dockstation-cast-sender.source"

if [[ ${1:-} == --install ]]; then
  echo "== installing into the phone's Debian"
  ../../android/termux.sh 'R=$PREFIX/var/lib/proot-distro/containers/debian/rootfs; [ -d $R ] || R=$PREFIX/var/lib/proot-distro/installed-rootfs/debian; cat > $R/usr/local/bin/dockstation-cast-sender && chmod 755 $R/usr/local/bin/dockstation-cast-sender && echo installed' \
    < "$OUT/dockstation-cast-sender"
  # Its libraries (Debian 13, libs.txt): FFmpeg (screen and sound capture, scaling), libvpx,
  # Opus, XCB, libyuv. (The updater, termux/update.py, installs the same list.)
  ../../android/termux.sh "proot-distro login --isolated --shared-tmp debian -- env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $(tr '\n' ' ' < libs.txt) < /dev/null > /dev/null && echo 'libraries ok'"
fi
