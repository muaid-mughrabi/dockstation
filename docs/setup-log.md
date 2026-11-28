# Setup log

What was done, in order, so it can be repeated on a fresh phone.

## 1. Connect adb over Wi-Fi

Pair once in Developer options → Wireless debugging → Pair device. Afterwards:

```
android/connect.sh
```

## 2. Keep the phone awake while charging

Developer options → **Stay awake** (or `android/settings.sh apply`). Without it the phone
locks after the screen timeout and the monitor goes black.

## 3. Install Termux:X11

Download `termux-x11-universal-release.apk` from the `nightly` release of
github.com/termux/termux-x11, check its sha256 against the release, then:

```
adb install -r termux-x11-universal-release.apk
adb shell pm grant com.termux.x11 android.permission.POST_NOTIFICATIONS
```

## 4. SSH into Termux

Typed once into Termux on the phone (here via `adb shell input text`):

```
pkg install openssh
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo '<contents of ~/.ssh/pocket_desktop_ed25519.pub>' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
sshd
```

After a phone reboot, `sshd` must be started again in Termux.

## 5. X server

```
android/termux.sh 'pkg install x11-repo && pkg install termux-x11-nightly'
android/termux.sh push
android/termux.sh '~/pocket-desktop/x11-prefs.sh && ~/pocket-desktop/x11.sh start'
android/show-desktop.sh
```

Result: X screen 2560x1440 fullscreen on the monitor.

### Gotchas found

- `pkill -f "termux-x11 :0"` inside an `ssh '...'` command kills the SSH session itself,
  because the pattern also appears in that shell's own command line. Use the scripts.
- Termux's `xterm` is actually `aterm` (no `-fa`/`-fs` font options).
- Launched as a floating window, Termux:X11 only gets 2560x1265; launch with
  `--windowingMode 1` and the `fullscreen` preference to get the full 2560x1440.

## 6. Debian + XFCE

```
android/termux.sh push
android/termux.sh '~/pocket-desktop/install-desktop.sh muaid'   # ~15 min, ~1.5 GB
android/termux.sh '~/pocket-desktop/desktop.sh start'
android/show-desktop.sh
```

Debian 13 runs `--isolated` (only Termux's tmp dir is shared, for the X11 and D-Bus sockets),
so the container cannot see the Termux home directory or phone storage.

### Gotchas found

- **proot-distro 5.x** installs from Docker images (`debian:stable`) and, by default, shares
  the Termux home directory and most of the Android filesystem. Use `--isolated`.
- `proot-distro list` writes to stderr.
- **D-Bus under proot**: the session bus rejects clients because proot fakes the uid but the
  kernel reports the real Android uid. Symptoms: black/empty top panel, `xfconf-query` hangs or
  says "The connection is closed", settings don't apply. Fixed by
  `/etc/dbus-1/session-local.conf` (anonymous auth + `allow user="*"`).
- **OpenGL**: without `libgl1`, xfwm4's compositor aborts (clicks then do nothing, the mouse
  only moves). With Mesa installed, every OpenGL probe hangs on Termux:X11's DRI3 — the XFCE
  session never finishes starting. `LIBGL_DRI3_DISABLE=1` (in `/etc/environment` and the
  session) gives working software OpenGL (llvmpipe, OpenGL 4.5).
- On the Play Store Termux, programs run via Android's linker, so `pgrep -x <name>` never
  matches. Match the full path: `pgrep -f "^$PREFIX/bin/pulseaudio( |$)"`.
- A stale `$PREFIX/tmp/.X11-unix/X0` after stopping X makes the next start look ready before
  it is; `x11.sh` now removes it and waits until `xdpyinfo` answers.
- Commands run in a second `proot-distro login` die when it exits (`--kill-on-exit`), so
  long-running desktop programs must be started from inside the session.
- `adb screencap` shows the top ~56 px of the monitor black even though the panel is drawn
  there; trust the monitor, not the screenshot, for that strip.
- **Frozen picture**: after restarting the X server, the Termux:X11 app can keep showing the
  last frame — the pointer moves (the app draws it) but clicks seem to do nothing because the
  results are never shown. Restarting the app fixes it; `android/show-desktop.sh` now always
  does that. X and the desktop keep running meanwhile.
- xfwm4's compositor is currently off (`use_compositing=false`) while diagnosing; with
  software rendering it mostly costs CPU (shadows, transparency).

## 7. Brave

```
scp debian/apps/brave.sh <phone>:../usr/tmp/brave.sh
android/termux.sh 'proot-distro login --isolated --shared-tmp -e LINUX_USER=muaid debian -- bash /tmp/brave.sh'
```

Installs `brave-browser` from Brave's APT repo (arm64), a `/usr/local/bin/brave` launcher
with `--no-sandbox --test-type --disable-dev-shm-usage --password-store=basic`, a menu
entry using it, and makes it XFCE's default web browser (dock icon, links).
Brave 1.100.59 started from the dock and showed its welcome page.

## 8. Phantom process killer

Android 12+ kills an app's child processes beyond 32. With XFCE + Brave + helpers, Termux lost
the X server, desktop, Brave and sshd at once; the Termux terminal showed
`[Process completed (signal 9)]`. Fixed with `android/settings.sh apply`
(= Developer options > "Disable child process restrictions", plus
`device_config activity_manager max_phantom_processes`, with config sync pinned so Google's
remote config does not reset it).

## 9. GPU through VirGL

`pkg install virglrenderer-android`; `desktop.sh` starts `virgl_test_server_android`, which
draws with Android's Adreno driver. Debian apps opt in with `gpu <command>`
(`GALLIUM_DRIVER=virpipe`), talking through the shared `/tmp/.virgl_test` socket.

glmark2 at 1280x720, software (llvmpipe) vs GPU (virgl, Adreno 740):

| scene | llvmpipe | virgl |
|---|---|---|
| terrain | 4 FPS | 29 FPS |
| refract | 12 FPS | 42 FPS |
| shading (phong) | 117 FPS | 82 FPS |
| texture | 215 FPS | 79 FPS |

Heavy 3D is 3-7x faster; light drawing is slower (every frame is copied back), so GPU stays
opt-in per app rather than global.

Brave in GPU mode ("Brave Web Browser (GPU)" menu entry): `brave://gpu` shows
`ANGLE (Mesa, virgl (Adreno (TM) 740), OpenGL ES 3.2)`, compositing/WebGL/WebGPU hardware
accelerated. GPU rasterization renders pages with no text, so it uses
`--disable-gpu-rasterization`.

`glxinfo` fails with `BadMatch (X_GetImage)` under virpipe because it never maps its window;
programs that show a window (glmark2, Brave) work.
