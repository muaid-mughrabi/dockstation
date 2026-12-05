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
echo '<contents of ~/.ssh/dockstation_ed25519.pub>' >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
sshd
```

After a phone reboot, `sshd` must be started again in Termux.

## 5. X server

```
android/termux.sh 'pkg install x11-repo && pkg install termux-x11-nightly'
android/termux.sh push
android/termux.sh '~/dockstation/x11-prefs.sh && ~/dockstation/x11.sh start'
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
android/termux.sh '~/dockstation/install-desktop.sh muaid'   # ~15 min, ~1.5 GB
android/termux.sh '~/dockstation/desktop.sh start'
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

## 10. Automatic start and Linux ⇄ Android switching

Findings that shaped the design:
- `cmd display get-displays` works from Termux (no adb, no root) and reports the monitor as
  `type EXTERNAL` — enough to detect plugging in.
- Termux cannot open an app on a chosen display: `am start --display` fails with
  `package=com.android.shell does not belong to uid=…`, and Termux's own `am` has no
  `--display`. Only an app may do it (`ActivityOptions.setLaunchDisplayId`).
- The Play Store Termux has no `RunCommandService`, so other apps cannot make it run scripts.
  Opening Termux runs `~/.bashrc`, which is used to start `dockstationd`.

Pieces:
- `app/` — Dockstation app. `CommandReceiver` (`am broadcast … --es cmd linux|android|home`),
  `LinuxActivity` ("Linux Desktop" icon), `BootReceiver` (opens Termux at boot, then home).
  Full screen via the hidden `ActivityOptions.setLaunchWindowingMode` (allowed here; falls back
  to full-size bounds).
- `termux/dockstationd.sh` — polls for the monitor every 3 s, starts the desktop and asks the app
  to show it; on unplug releases the wake lock and returns the phone home; keeps sshd running;
  reads `android`/`linux` from the FIFO `$PREFIX/tmp/dockstation.cmd` (`/tmp/…` in Debian).
- `debian/dockstation-linux.sh` — `dockstation android|linux`, an "Android" dock button and
  Ctrl+Alt+A (added at login by `dockstation-session-setup`).

Building the app on the phone (`app/build.sh`):
- Termux's `aapt/android.jar` has resources only (no classes): the script downloads Google's
  platform jars (SHA-1 checked): API 35 to compile Java, API 33 to link resources, because
  Termux's aapt2 cannot parse newer resource tables ("illegal map type 'string'").
- No lambdas (android.jar lacks `LambdaMetafactory` for javac) and no anonymous classes
  (Termux's d8 crashes on them) — use named classes.
- The signing key is `~/.dockstation/app-signing.jks` on the phone; keep it, updates must be
  signed with it.

One-time setup on the phone:
```
android/termux.sh push
android/termux.sh 'cd ~/dockstation/app && ./build.sh'          # builds dockstation.apk
scp …:dockstation/app/build/dockstation.apk . && adb install -r dockstation.apk
adb shell appops set app.dockstation SYSTEM_ALERT_WINDOW allow  # open screens from background
adb shell am start -n app.dockstation/.LinuxActivity            # leave "stopped" state once
android/settings.sh apply                                       # incl. KeyInterceptor
android/termux.sh 'cat ~/dockstation/bashrc-snippet.sh >> ~/.bashrc'
android/termux.sh '~/dockstation/dockstationd.sh ensure'
```
(Without a computer: open the APK from Termux with `termux-open` to install, and allow
"Display over other apps" for Dockstation in Android settings.)

Interference fixes:
- Termux:X11 `showIMEWhileExternalConnected:false` — Android's floating keyboard toolbar
  (keyboard/emoji/language buttons) no longer appears over Linux.
- Termux:X11 KeyInterceptor accessibility service — Alt+Tab, Super, Ctrl+Space go to Linux.
- Mouse capture (step earlier) — Android's edge bars no longer pop up.

Tested: Ctrl+Alt+A → Android desktop on the monitor; "Linux Desktop" icon on the monitor →
Linux full screen (2560x1440). Not yet tested: unplug/replug, reboot.

## 11. Re-plugging and input focus

- **Re-plug came back small (544x974).** On unplug, Android moves the Termux:X11 window to the
  phone as a floating window; on re-plug the monitor gets a new display id (2 → 3) and the app's
  "show Linux" request, sent right away, brought that floating window over unchanged. The same
  request a few seconds later makes it fullscreen. `dockstationd` now checks that the X screen
  matches the monitor's size and repeats the request (up to 3 times, 3 s apart).
- **Input focus.** Android 15 (no root) gives keyboard and mouse to one display at a time;
  touching the phone moves focus there (`mTopFocusedDisplayId=0`). The app's quick-settings
  tile **Desktop** (and the **Linux Desktop** icon) bring Termux:X11 to the front on the monitor,
  which moves focus back. Termux:X11 re-takes the mouse (pointer capture) on the first click on
  the monitor. Tile added with `adb shell cmd statusbar add-tile app.dockstation/.DesktopTileService`
  (or by hand: edit the quick-settings panel).

## 12. Floating windows off (the real cause of the shrinking Linux view)

After the re-plug fix the Linux view shrank again to a 548x974 window centred on the monitor
(`mWindowingMode=freeform`, bounds `1006,195 - 1554,1169`) — Android's default size for a new
floating window. With floating ("freeform") windows enabled, Android's desktop windowing puts
an invisible caption bar (`Embedded{Caption of Task}`, frame `[0,0][2560,56]`) over the top of
every task on the monitor, even fullscreen ones, with controls to switch it to a floating
window. A click there while the mouse is not captured is enough.

`enable_freeform_support=0` (in `android/settings.sh`): the caption bar disappears, the Linux
view can only be fullscreen, switching Linux ⇄ Android still works. This was also the black
strip at the top of every `adb screencap` so far — screenshots now show the top panel.
Trade-off: Android apps on the monitor open fullscreen, one at a time.

## 13. Phone usable while docked; keyboard/mouse stay on Linux

Android 15 (no root) gives keyboard and mouse to the display with focus; touching the phone moves
focus there. Pulling focus back to the monitor (tried first) closes the phone's on-screen
keyboard, so the phone becomes unusable — replaced by forwarding:

- `app/…/InputRouterService` (accessibility service): when the phone has focus while Termux:X11
  is in front on the monitor, it filters key events from external keyboards (`onKeyEvent`) and,
  on Android 14+, takes mouse events (`setMotionEventSources(SOURCE_MOUSE)`), and sends them over
  127.0.0.1:47811 to `dockstation-input`. Otherwise it does nothing and input takes Android's
  normal path (Termux:X11 with pointer capture).
- `dockstation-input` (Debian, python3-xlib): injects with XTest — keys as X keycode =
  evdev scancode + 8, relative motion, buttons, wheel. First line must be `auth <token>`.
- The token is created by `desktop.sh` (`~/.dockstation/input.token`) and handed to the app by
  dockstationd in its (explicit) broadcasts.
- Quick-settings tile **Monitor input** switches it off/on.
- Status: `adb shell am broadcast … --es cmd status` (this phone suppresses app logs) — verified
  `forwarding=true` with the phone focused and Linux in front, `false` otherwise. Not yet verified
  with a physical keyboard/mouse (adb input counts as a virtual device, which is ignored).

## 14. Termux kept freezing (the cause of the SSH timeouts and some "frozen" desktops)

SSH stopped answering every minute or two: the listen queue filled and nothing was accepted.
`/sys/fs/cgroup/uid_10021/pid_28650/cgroup.events` showed `frozen 1`: ZTE's freezer
(`ro.vendor.feature.zte_feature_cgroup_freezer_v2`) froze Termux's whole process group — sshd,
dockstationd, the X server, XFCE — although Termux runs a foreground service
(`curProcState=4`, `isFrozen=true`). Battery "Unrestricted" was not enough. Turning off Android's
app freezer (`cached_apps_freezer=disabled`, Developer options › "Suspend execution for cached
apps") takes effect immediately (`use_freezer=false`); Termux stayed unfrozen.

Side findings while chasing it:
- OpenSSH 10's `PerSourcePenalties` can lock out an address that drops connections early;
  dockstationd adds `PerSourcePenaltyExemptList` for local networks (precaution).
- On this Termux build the sshd process name varies (`sshd`, `linker64`); dockstationd checks
  sshd's PID file instead (apps cannot read `/proc/net/tcp` on Android 10+).
- `android/termux.sh push` now sends everything in one SSH stream over a shared connection.
- Termux's d8 crashes on inner (non-static) classes too; `app/build.sh` now refuses them with a
  clear message.

## 15. Wireless displays

`dumpsys display` shows a `WifiDisplayAdapter` and the Miracast services (`wfdvndservice`,
`wifidisplayhalservice`) run, so Miracast receivers appear as a separate display (`type WIFI`).
dockstationd treats them like the USB-C monitor; the app's display lookup (presentation displays)
already includes them. Untested without a receiver.

## 16. Keyboard only — no mouse forwarding (two cursors)

With the mouse intercepted too (`setMotionEventSources(SOURCE_MOUSE)`), the monitor showed two
cursors: Android still draws its own arrow for an intercepted mouse (the pointer is moved before
accessibility filtering), and Linux drew its cursor from the forwarded motion. Forwarding worked
(status `sent=1962`), but the mouse does not need it: with the phone focused, Android's pointer
display stays the monitor (`PointerChoreographer: Pointer Display ID: 4`, `FocusedDisplayId: 0`),
so the mouse reaches Termux:X11 directly, which hides Android's arrow. App 0.5 forwards only the
keyboard. Clicking on the monitor makes it the focused display again, as with two screens.

## 17. Mouse back on the phone after re-plugging

The keyboard and mouse hang off the monitor's USB hub, so after plugging in they appear a moment
*after* the monitor. Android gives a newly connected mouse to the focused display — the phone —
even though dockstationd had already put Linux on the monitor. Bringing the monitor's front app
forward again assigns the mouse to the monitor (`Pointer Display ID` → the monitor) without
taking the phone's keyboard focus.

App 0.6: `InputRouterService` listens for new mice (`InputManager.InputDeviceListener`) and new
monitors (`DisplayManager.DisplayListener`) and, 1.5 s later, brings the monitor's front app
forward (Linux, Android's monitor desktop, or whatever app is there). Observing the mouse
directly would need `setObservedMotionEventSources` / `MotionEvent.getDisplayId()`, which the
public API 35 jar does not expose.

Updating the app can make Android drop its accessibility service from the enabled list;
`android/install-app.sh` builds, installs and re-applies everything.

## 18. App releases

The app APK is published as a GitHub Release (v0.6.0), so a setup needs no build tools or
`android.jar` (Google's SDK jars may not be redistributed; the build downloads them from Google).
`android/install-app.sh` downloads the latest release and checks GitHub's SHA-256; `--build`
builds from source on the phone. Releases are signed with the key created on the first phone
build (`~/.dockstation/app-signing.jks` in Termux, backed up outside the repo); Android only
accepts updates signed with the same key.

To publish a new version: bump `versionCode`/`versionName` in `app/AndroidManifest.xml`,
`android/install-app.sh --build`, copy `~/dockstation/app/build/dockstation.apk` from the phone,
`gh release create vX.Y.Z dockstation-X.Y.apk`.

## 19. Sound on the phone speaker; VS Code

Android sends all app audio to its current output — the monitor when one is connected (silent if
it has no speakers). Termux's `module-aaudio-sink` has no device option, so:
- `desktop.sh` starts PulseAudio with `~/.dockstation/dockstation.pa`: Termux's defaults, the TCP
  socket for Debian, a null sink **Phone speaker** (`phone_speaker`) and
  `module-simple-protocol-tcp` streaming its monitor as raw s16le/48 kHz/stereo on
  127.0.0.1:47812. (A description with spaces must be written
  `sink_properties='device.description="Phone speaker"'` in a .pa file.)
- App 0.7 (`AudioBridge`) reads that stream and plays it with an `AudioTrack` whose preferred
  device is `TYPE_BUILTIN_SPEAKER`; it plays only while non-silent audio arrives.
  `dumpsys media.audio_policy` showed the track's preferred port = "Speaker".
- Debian gets `xfce4-pulseaudio-plugin` (sound icon in the top panel, output choice) and
  `pavucontrol`.

VS Code: `debian/apps/vscode.sh` (Microsoft's arm64 repo, `code` 1.148; launcher adds
`--no-sandbox --password-store=basic`).

### Phone speaker: why the stream is an alarm (app 0.8)

With app 0.7 the track was routed to the speaker but silent: `dumpsys media.audio_flinger` showed
its gain as `-inf`, and `dumpsys media.audio_policy` showed the MUSIC volume group at -758 dB on
every speaker output while media is routed to the monitor (notification/ring/system were muted by
the ringer mode too). The ALARM group stays audible on the speaker, so `AudioBridge` uses
`USAGE_ALARM` (gain then -30 dB here); loudness follows Android's alarm volume.

"Video runs slower" was not the audio (PulseAudio ~5 % of a core, app 0.2 %): Brave's GPU
process used ~90 % drawing a maximised 2560x1440 video — see docs/benchmarks.md.

App 0.9 tried MEDIA again: still gain `-inf` on the speaker while the monitor is connected
(Android avoids playing media twice, even when the monitor has no speakers; regular apps cannot
change media routing, and `cmd audio` has no routing command). App 0.10 is back to ALARM.

### Phone speaker after re-plugging (app 0.11)

After unplugging and re-plugging the monitor the phone speaker stayed silent: Android re-routed
audio, the app's stream broke (PulseAudio: `protocol-simple.c: write(): ... 32`, broken pipe) and
the player never came back (`phoneSpeaker=not-connected`), while Brave kept playing into the
`phone_speaker` sink. App 0.11 rebuilds the AudioTrack when a write fails or it is not initialised,
and catches any runtime error in the player thread instead of letting it die.

`connect.sh` now also uses adb's own mDNS connection (`adb-…._adb-tls-connect._tcp`) when that is
the only one — the advertised IP:port can be stale after Wireless debugging is re-enabled.

### Re-plugging, round 2 (app 0.12) and pausing media on unplug

0.11 still ended `not-connected` after a re-plug, without a crash. Likely the player thread hung
releasing the old AudioTrack while Android re-routed audio (it marked itself disconnected before
releasing). App 0.12: when a monitor is connected and the player is not connected, a fresh player
thread is started and the old one abandoned (generation counter); the status reply now shows the
player's stage, attempts and last error (`phoneSpeaker=playing,stage=pump(4s),attempts=1,…`).

Unplugging now pauses media like unplugging headphones: dockstationd runs
`playerctl --all-players pause` in the session (MPRIS; Brave is `brave.instanceN`). `playerctl` is
installed by `debian/dockstation-linux.sh`.

### App 0.13

Status after a re-plug showed `mouseFixes=0` and the player `stage=release-track(76s)`:
- The mouse fix was skipped because it was tied to the "Monitor input" tile (keyboard forwarding),
  which was off. It now always runs while a monitor is connected.
- `onDisplayAdded` compared the new display with `externalDisplay()` immediately, when Android
  had not finished setting it up, so neither the mouse fix nor the player restart fired. It now
  schedules the check 1.5 s later.
- Confirmed: the player hangs in `AudioTrack.release()` while Android re-routes. A 5 s watchdog
  starts a fresh player when one is stuck in an Android audio call; an abandoned thread no
  longer overwrites the status.

## 20. Mouse on the phone after re-plugging: take it over (app 0.14)

Android 15 here assigns the mouse ("Pointer Display ID" in `dumpsys input`) by rules apps cannot
influence: tapping the monitor moved keyboard focus but not the mouse; restarting Termux:X11 on the
monitor and simulated mouse clicks did not either (simulated mouse events are redirected to the
pointer display). So app 0.14 (`MouseRouter`) watches the mouse without taking it
(`setObservedMotionEventSources`) and, when mouse events arrive on the phone while Linux is in
front on the monitor, takes the mouse and drives Linux's pointer through dockstation-input
(relative motion, buttons, wheel). Android's arrow stays on the phone, so the monitor shows one
cursor. Both calls are hidden API on Android 15 → `hidden_api_policy=1` (in `settings.sh`); without
it the app reports `mouse=unsupported` and leaves the mouse alone.

## 21. Wireless to a TV: Miracast, then an own stream

**Miracast works but is blurry.** The TV (Changhong, Google TV 14) has a Miracast receiver in its
*Multi-Screen Share* app ("Mirror for Android"). The phone connected (accept the TV's "Invitation to
connect" within ~20 s, or it times out), Android made it a second display (`type WIFI`) and
dockstationd showed Linux on it, but at **640×480**. In the RTSP handshake (TV log) the TV offers
`wfd_video_formats: 00 01 01 08 0001ffff 0f3fffff ... 0500 02D0`: its *native* mode byte `00` means
CEA index 0 = 640×480, and the maximum is 1280×720. The phone's Qualcomm source (wfdconfig.xml
allows up to 4K) chose 640×480. Not fixable without root on either side.

**Own stream instead.** Test: `scrcpy --new-display=1920x1080/160 --start-app=com.termux.x11` from
the computer made a 1920×1080 virtual display; Termux:X11 resized X to 1920×1080 and the phone
encoded it (H.264, hardware). So: the TV app asks for its size, the phone does the same by itself:
- Creating such a display needs Android's **shell** user (apps may not make public virtual
  displays others can launch on). Termux gets it the way LADB/Shizuku do: `pkg install
  android-tools`, then `adb pair 127.0.0.1:<port> <code>` with the phone's own *Pair device with
  pairing code*, once. Termux's adb has no mDNS (`unknown host service 'mdns:check'`), so
  `stream.py` finds the Wireless debugging port with its own small mDNS query (works from the
  phone itself; stale ports are listed too, so every port is tried).
- The scrcpy server (unmodified, version-pinned, SHA-256 checked) runs as shell with
  `new_display=WxH/dpi`, `audio_codec=raw audio_dup=false` (the phone's sound goes to the TV
  instead), `control=false`. Its display is named "scrcpy"; `stream.py` writes the new display's id
  to `~/.dockstation/stream.display`, and dockstationd treats it like a monitor.
- Input does not go through Android: the TV app sends evdev scancodes and pointer-capture mouse
  deltas, the relay hands them to dockstation-input (XTest). So Android on the TV screen could not
  be controlled; the dock's Android switch is ignored on the stream.
- When the stream ends, the virtual display is destroyed with its content (Termux:X11's activity),
  so Linux does not land on the phone screen: dockstationd does not send the phone home then.
- Python pitfall found in a local test: `socket.close()` does not close the connection while a
  `makefile()` reader exists; `shutdown(SHUT_RDWR)` first, or the TV never sees the end.
- **First run (2026-11-28):** `install-tv.sh` paired nothing new (Termux was paired before),
  downloaded the server, built and installed the TV app. The TV connected within seconds; display
  16 at 1920×1080, Linux resized to it and appeared on the TV, sharp (the TV's own screenshot shows
  the stream). Keyboard and mouse plugged into the TV worked. With the phone's screen off
  (`mWakefulness=Dreaming`) the stream kept updating. Not yet checked: sound, lag.
- **Lag report and first measurements (2026-11-28).** The person found the mouse slower than on
  the cable and a video in Brave "practically unusable". Changes (TV app 0.2): the TV draws its own
  pointer and sends absolute positions; Linux's pointer is hidden (XFixes) while the TV is
  connected; the TV asks for minimal post-processing (game mode); the encoder gets `latency=1` and
  Qualcomm's low-latency switch; the relay logs encoder fps and Mbit/s, the TV reports shown fps,
  network round trip and its decoder. Measured: decoder `OMX.MS.AVC.Decoder` (hardware, supports
  low latency), network round trip 4–18 ms, encoder ≈12 fps on a quiet desktop. With a video
  resumed in Brave the encoder produced only 0–4 fps, so the frames are lost before encoding
  (Linux/Termux:X11 drawing into the virtual display, or the video was not really playing). Memory
  was tight (372 MB free, 4.8 GB swap, VS Code and Brave open). Next: measure X's own frame rate
  while a video plays, with the stream and with the cable.

## 22. A USB-C HDMI dongle that drops the picture

With one USB-C hub/dongle (HDMI to a Huawei AD80HW, 1920×1080) the screen showed a picture for a
few moments after plugging in, then black or "no signal". Android meanwhile reported the display
ON with Linux in front, and every 20–70 s it disappeared and came back as a new display id
(24 → 25 → … → 32); charging through the hub never dropped. It also happened while only Android's
launcher was on the screen, so neither Linux nor Dockstation caused it. Another dongle on the same
screen: stable (one display id for minutes). Likely the first dongle's DisplayPort-to-HDMI
converter (or its HDCP handling). Symptoms to recognise it: `dockstationd.log` shows "monitor
connected (display N)" with N increasing every minute or so.

Two robustness fixes from it:
- dockstationd treats a monitor as unplugged only after two polls without it (~3–6 s): a short
  drop no longer pauses media or sends the phone home.
- App 0.15: after "linux", the app checks ~2.5 s later that Termux:X11 really is in front on the
  monitor and asks again (up to 3 times; `linuxRetries` in its status). After one reconnect Android
  had left its launcher in front, and dockstationd's size check passed anyway because Linux
  already had the monitor's size. (Termux cannot read the app's status itself: its `am` sends
  broadcasts without waiting for a result.)

## 23. YouTube via mpv; Linux always on (services) with the screen off

**Smooth YouTube.** Brave in proot shows ~16 fps on YouTube (see benchmarks); mpv on the Termux side
plays 1080p60 with the phone's hardware decoder at 60 fps. Packages (Termux): `mpv-x` from x11-repo
(plain `mpv` has no X11 output), `yt-dlp` updated with pip (the packaged one got 403 from YouTube).
Ctrl+Alt+P (`dockstation-play-tab` in Debian) reads the browser tab's address (Ctrl+L, Ctrl+C,
clipboard restored), pauses the tab via playerctl and sends `play <url> <seconds>` through the FIFO;
dockstationd starts `mpv --hwdec=mediacodec-copy --vo=x11 --ao=pulse --fs` with the URL as a plain
argument (http/https only). With mpv's defaults it picked Android's audio (opensles) and probed GPU
outputs first, hence `--ao=pulse --vo=x11`.

**A second use case: Linux always on.** Until now Linux only had to run while a monitor was
connected. Running a server in Debian that other machines reach (a remote-development backend, in
the author's case) means Linux must keep running with the screen off and nothing plugged in:
- dockstationd keeps scripts in `~/.dockstation/services/` running (`status`/`start`/`stop`; a line
  `# keep-awake` holds Termux's wake lock while it runs). `termux/in-debian.sh` runs a command in
  Debian for them. Check the real process in `status`: `$!` of `setsid … proot-distro login …` is
  only the launcher, which exits; a pidfile check made dockstationd start the server every poll
  (and every `termux-wake-lock` updated Termux's high-priority notification, which vibrated).
- `~/.dockstation/hostname` sets Linux's hostname (`proot-distro login --hostname`; default
  "localhost"), for programs that name the machine after it; add `127.0.1.1 <name>` to Debian's
  /etc/hosts.
- **Termux killed with the screen off.** `dumpsys activity exit-info com.termux`: "USER REQUESTED,
  FORCE STOP ... from pid (system)" 2.5 minutes after the screen locked (usagestats:
  SCREEN_NON_INTERACTIVE 08:55:09, TermuxService stopped 08:57:36), with nobody touching the phone:
  RedMagic's "Apps AI-control" cleans up apps on "System control". Fix: Settings › Battery › Apps
  AI-control › Termux, Termux:X11 and Dockstation › Auto-start, Secondary launch and Background
  running = Allowed (the power-manager screens are not exported, so this is done in the UI).

## 24. The mouse on the phone again: Android dropped the accessibility service (app 0.16)

With a monitor connected the mouse moved on the phone again; the app reported
`service=not-running mouse=off`, and `enabled_accessibility_services` only listed Termux:X11.
Android removes an app's accessibility service from that list when the app is force-stopped, and
RedMagic's battery cleanup force-stopped the app several times (`exit-info`: FORCE STOP from
system). App 0.16 gets `WRITE_SECURE_SETTINGS` (granted by `install-app.sh` with `pm grant`, never
asked for) and puts its own service back whenever dockstationd contacts it (every monitor
connection) and after boot. Tested by removing it by hand: back after the next broadcast.

## 25. Brave: "profile appears to be in use by another computer" after the hostname change

Chromium locks its profile with a symlink `SingletonLock -> <hostname>-<pid>`. Termux had been
killed with Brave open, leaving `localhost-27145`; with Linux now called differently, Brave took the
stale lock for one held by another computer and refused to start. Fix: remove `Singleton{Lock,
Socket,Cookie}` while no Brave runs. `desktop.sh start` now does that when it starts a fresh XFCE
session (no browser can be running then).

## 26. "Install YouTube" app windows: no proot flags, no address bar

Brave offers to install sites as apps. The shortcut it creates runs
`/opt/brave.com/brave/brave-browser --app-id=…`, bypassing `/usr/local/bin/brave` and its flags; with
Brave already open the window opened in the running instance, but from a cold start Brave failed
(no `--no-sandbox` under proot). `debian/apps/brave.sh` now diverts the real binary
(`dpkg-divert … /opt/brave.com/brave/brave.real`; Brave's wrapper calls `"$HERE/brave" "$@"`) and
puts a small script in its place that adds the flags, so every way of starting Brave gets them.
Tested: a cold start through Brave's own wrapper runs with `--no-sandbox`.
Ctrl+Alt+P reads the address bar, which app windows (`WM_CLASS crx_…`) do not have; it now says so
(use ⋮ › Open in Brave). Reading the page address from Brave's MPRIS metadata instead was not
possible to verify: a temporary Brave profile started with the session's D-Bus address showed no
MPRIS player for a local test video (the pause on unplug, which also uses MPRIS, did work with the
normal profile earlier).

## 27. Always-on, but asleep when idle; a tunnel that hung for 21 hours

- **Energy, 3 h after a full charge:** 952 mAh used: screen 480, a misbehaving Gmail 247 (CPU in
  the background), Termux (Linux, a server, its tunnel) 29. Hidden cost: Termux's wake lock had
  been held 1 h 46 min and the CPU never deep-slept (`batterystats`: uptime = 100 % of realtime).
- **Wake lock only when needed** (dockstationd): docked, or a service with `# keep-awake` running,
  or one with `# awake-when-busy` whose `busy` says it works. Test with the wake lock released and
  the screen off: a T3 Connect address checked every 30 s answered 22/24 times (the 2 misses were
  the tunnel starting), and the CPU slept ~40 % of the time despite those checks.
- **A hung tunnel:** after a Wi-Fi change (and a moment with DNS unreachable) the server's
  cloudflared stopped reporting and never reconnected for 21 hours; the server asked for "recovery"
  every 3 minutes in vain. A service's `status` can check its public address and fail after
  repeated misses, so dockstationd restarts it.
- Termux was force-stopped once more with the screen locked although Apps AI-control allowed it.
  Possibly the power manager's "abnormal power use" detection (`com.zte.powersavemode/.receiver.
  AbnormalReceiver`) flagging a wake lock held for hours: one more reason to hold it only when needed.

## 28. Plasma Mobile on the phone screen: tried, removed

Goal: a touch-first Linux interface on the phone screen when no monitor is connected. Mobian,
postmarketOS and Droidian would replace Android and have no port for this phone (Snapdragon 8 Gen 2;
even a LineageOS port for the related 8S Pro was abandoned). So Plasma Mobile 6.3.6 from Debian 13,
nested in Termux:X11:
- `startplasmamobile` runs, KWin then opens as an X11 window. Needed: `qt6-svg-plugins` (without it
  no icons; not pulled in with `--no-install-recommends`), the `qml6-module-org-kde-kirigamiaddons-*`
  modules (else "formcard is not installed"), and the window size: Plasma starts
  `/usr/bin/kwin_wayland_wrapper` by absolute path, so `--width/--height/--scale` needed a diverted
  wrapper. Starting kwin_wayland yourself with `--exit-with-session plasma_session` gives two KWins.
- Result: starts, taps work, low CPU at rest (plasmashell 2–4 %), ~1.3 GB memory, ~25–30 screen
  updates/s, icons and text drawn at a third of the intended scale, no battery/network status (no
  system D-Bus services under proot).
- Verdict from use: touch arrives in Linux as a mouse (a visible pointer), animations are slow
  without the GPU. Not a touch-first experience; removed (dpkg-divert undone, 457+29 packages purged).

## 29. The phone's GPU without root (Turnip on KGSL); Linux files in Android's Files app

- **The GPU is reachable:** `/dev/kgsl-3d0` (Android's Adreno interface) is readable and writable
  by apps. Termux's `mesa-vulkan-icd-freedreno` (Turnip) uses it natively. Debian's Mesa only knows
  `/dev/dri`, so `debian/gpu-turnip.sh` builds Mesa 26.0.6 with `-Dfreedreno-kmds=kgsl` and Zink
  into `/opt/mesa-kgsl` (Debian's own Mesa untouched); `turnip <app>` sets the loader variables.
  `turnip glxinfo -B` → "zink Vulkan 1.4 (Turnip Adreno (TM) 740)".
- **Brave:** on the GPU through ANGLE/Vulkan (`--use-angle=vulkan`) YouTube full screen goes from
  9 to 45 presented frames/s (`docs/benchmarks.md`). Zink (OpenGL) reaches 30.
- **A 1-pixel column of coloured garbage** at the page's left edge with ANGLE/Vulkan. Not UBWC
  compression (`TU_DEBUG=noubwc` did not help); gone with `--disable-gpu-rasterization` (pages
  drawn by the CPU, composited and video on the GPU). Brave's launcher now uses that combination
  whenever `/usr/local/bin/turnip` exists; menu entry "(no GPU)" (`DOCKSTATION_NO_GPU=1`) as fallback.
- **The monitor went black for moments** twice while GPU tests ran. Android kept reporting the
  display as on and screenshots of it were normal, so the signal to the monitor dropped. A minute
  of `glmark2` on Turnip alone and then normal use of Brave on the GPU did not repeat it; cause
  unknown (suspected: power draw through a hub that also charges the phone).
- **Linux files on Android:** Termux's DocumentsProvider (Files app sidebar → Termux) serves
  `$HOME` by absolute paths and follows symlinks, so `~/Linux` → the Debian home makes Linux's files
  openable and editable from Android apps. Its search skips targets outside `$HOME`.
  `install-desktop.sh` makes the link. Checked: Files → ☰ → Termux → Linux → Desktop lists the
  files, and a text file there opens in Chrome. On this phone Android's own Files app
  (`com.google.android.documentsui`) has no icon; ZTE's file manager cannot show Termux. It opens
  through an intent: `am start -a android.intent.action.VIEW -t vnd.android.document/root -d
  content://com.android.externalstorage.documents/root/primary`, or from any app's "open file".

## 30. "Not connected" on the phone; an idle rule by use, not by unplugging; VS Code on the GPU

- **Symptom:** "Linux Desktop" tapped on the phone showed Termux:X11's "Not connected". The desktop
  had been stopped 10 minutes after unplugging (section 27), and nothing could start it again: the
  app can only open screens, and the Play Store Termux takes no commands from apps.
- **A way from the app to Termux:** `termux/request.py` (started by dockstationd) listens on
  127.0.0.1:47813 for one line "token command" (the input token the app already has) and passes
  allowed commands to dockstationd's FIFO. 47812 was taken (the phone-speaker audio). App 0.17
  sends `linux` when "Linux Desktop" is tapped on the phone; without a monitor dockstationd starts
  the desktop and shows it on display 0.
- **Idle rule:** stopping "10 minutes after unplugging" also hit someone using Linux on the phone.
  Now: no monitor, X idle for the whole time (`xprintidle`: touch, keys and mouse reset it), no
  MPRIS player playing, no mpv. Checked at most once a minute (one `in-session.sh` call).
- **"Linux files" icon** (app 0.17): this phone's built-in Files app has no icon. It opens only
  roots by intent (a VIEW of the Linux folder's document URI fell back to Downloads), so the icon
  opens the Termux root, one tap from Linux.
- **VS Code on the GPU:** its launcher gets the same Turnip + ANGLE/Vulkan + CPU rasterization as
  Brave (its CLI warns the flags are unknown "but still passed to Electron/Chromium"). The GPU
  process opens `/dev/kgsl-3d0`; no garbage at the edges.

## 31. Blender would not open from the menu

The benchmarks started Blender through `turnip`; the menu entry (`Exec=blender %f`) did not, so it
got Debian's software OpenGL (llvmpipe), which dies here with "Illegal instruction" (exit 132)
before Blender opens a window (also "expected absolute path: --shm-helper"). `debian/apps/blender.sh`
installs Blender and `/usr/local/bin/blender`, which starts it through `turnip`; the desktop's PATH
has `/usr/local/bin` before `/usr/bin`. The official Android tablet demo (Blender 5.3.0-alpha) crashed
at start on this phone (`docs/benchmarks.md`).

## 32. No physical keyboard: the phone screen and the phone as touchpad

Two gaps: on the phone screen Termux:X11's own keyboard was hard to reach (the Back button, hidden in
full screen) and its key bar was switched off for the monitor; on the monitor without a keyboard or
mouse nothing could type or click at all.
- **Settings follow the screen** (dockstationd `x11_profile`): phone = `showAdditionalKbd:true`,
  `touchMode:3` (direct touch); monitor = no key bar, `touchMode:1` (trackpad). Valid touchMode values
  from the APK's resources (`aapt2 dump resources`): 1 Trackpad, 2 Simulated touchscreen, 3 Direct
  touch. Switched when Linux opens on the phone, when the monitor goes away, and when one connects.
- **Touchpad** (app 0.18, `TouchpadActivity`): pointer, clicks, scrolling and keys over the existing
  dockstation-input connection; Android's keyboard through an `InputConnection` with no suggestions
  (so characters arrive one by one; composing text is still handled by diffing). dockstationd sends
  `touchpad` on a monitor connection; the app opens it only without an external keyboard/mouse.
- **Typing any character:** dockstation-input got `t <text>`. Characters missing from the keyboard
  map are put on free keycodes, taken in turn (one shared spare keycode made every character of a fast
  burst come out as the last one). A GTK entry (`zenity --entry`) got
  "Hello Wörld äöüß é ñ مرحبا 👍 end" exactly, in a burst and at phone-keyboard pace.
- Test pitfalls (not bugs): `in-session.sh` ends what it started when it returns (Mousepad
  "vanished"); xfwm4's focus-stealing prevention makes `xdotool windowactivate --sync` wait forever;
  python-xlib's and xev's (C locale) own keymap/strings showed wrong characters for remapped keys;
  restarting dockstationd does not restart dockstation-input (kill it; `desktop.sh start` restarts it).

## 33. One icon; pointer or touch on the phone screen; "Privacy protected"

- **One icon** (app 0.18): Linux Desktop, Linux files and Touchpad were three launcher icons.
  Now only `LinuxActivity` ("Dockstation") is one: tap = Linux on the monitor + touchpad on the phone
  (monitor connected) or Linux on the phone; long-press = static shortcuts (`res/xml/shortcuts.xml`:
  Linux files, Linux desktop via action `app.dockstation.DESKTOP`, Touchpad).
- **Pointer or touch on the phone screen:** the key bar's TOUCH key (first an emoji, which the user did not like) is a Termux:X11 macro key
  (`{macro: 'CTRL ALT m', display: 'TOUCH', popup: 'PREFERENCES'}`), XFCE runs `dockstation touchmode`
  on Ctrl+Alt+M, dockstationd flips `touchMode` 3 ⇄ 1 and remembers it in `~/.dockstation/phone-touch`.
- **termux-x11-preference cuts values at every ":"**: `extra_keys_config:[[...{key: ...` was stored
  as `[['ESC','/',{key` (a broken key bar), and one call hung for 10 minutes. The broadcast it uses
  takes the value whole: `am broadcast -a com.termux.x11.CHANGE_PREFERENCE -p com.termux.x11 --es
  extra_keys_config "<value>"` (x11-prefs.sh does that now).
- **"Privacy protected" on the monitor** when the touchpad opened: the touchpad's hidden keyboard
  field was declared a visible-password field (so keyboards send characters at once). RedMagic covers
  an external display while a password field is active on the phone (it also showed while another
  app was typing on the phone). Now a plain text field without suggestions or learning, focusable only
  while ⌨ is used. Not yet confirmed on the device.
- **Pointer gone after tapping Dockstation with a mouse connected:** the tap opened the touchpad on
  the phone, the focus went there and Android assigned the mouse to the phone; the app then drove
  Linux's pointer itself (`mouse=taken`) but no pointer was visible on the monitor. The icon now
  opens the touchpad only without a physical keyboard or mouse (`Screens.hasExternalInput`).
- **"3 Dockstation apps":** home-screen icons placed for 0.17's extra launcher icons (Linux files,
  Touchpad) can stay behind after those stopped being launcher icons; remove them by hand.

## 34. "Closed unexpectedly" in Brave after the desktop stopped itself

Brave's profile said `"exit_type":"Crashed"` with no crash reports: the desktop's idle stop sent
SIGTERM to the whole session (`kill -- -<sid>`), proot got it too, ended at once and, with
`--kill-on-exit`, killed Brave before it could close. So Brave showed "closed unexpectedly" and
recovered at the next start, on top of a cold start of the whole desktop.
`desktop.sh stop` now first sends SIGTERM to the session's programs only (not proot nor XFCE's own
parts), waits up to 15 s, then ends the session. A throwaway Brave closed that way in 1 s and recorded
`"exit_type":"SessionEnded"` (opens normally). Pausing the desktop (SIGSTOP) instead was considered
and not taken.

## 35. No pointer on the monitor after using Linux on the phone

Linux was on the phone (touch), then a monitor with a mouse was plugged in: Android kept the mouse on
the phone, the app took it (`mouse=taken`) and moved Linux's pointer, but the monitor showed no
pointer at all, so there was no usable input. Termux:X11 draws its pointer in its own small surface
and only after it received input itself; a taken mouse never gives it any. Shown by experiment: one
`input touchscreen -d <monitor> swipe` on its view (trackpad mode: moves, no click) and the pointer
appeared in the screenshot. App 0.18 now does that as an accessibility gesture (out and back, 80 px,
`canPerformGestures`) whenever it takes the mouse (`InputRouterService.revealPointer`).
- Recorded sequence (Linux on the phone in touch mode, then the monitor plugged in): the mouse first
  landed on the phone (`Pointer Display ID: 0`), the app took it (Android's arrow on the phone moves
  too: Android positions it before the accessibility filter consumes the event, hence a "double
  pointer"), and 3 s later, after the reveal swipe on the monitor, Android moved the mouse to the
  monitor and the app let go. A touch on the phone did not move a mouse that was on the monitor.

## 36. Phone speaker silent after app reinstalls; pointer at once; tap-and-drag

- **Silent "Phone speaker":** after reinstalling the app (13:54, and again after it was uninstalled by
  accident) PulseAudio logged `protocol-simple.c: write(): ... 32` and had no recording stream any
  more (`pactl list short source-outputs` empty; `/proc/net/tcp` only the listening socket on
  47812), while the app still said `phoneSpeaker=idle,stage=pump(717s)`: its player thread hung in
  a blocking call, and the watchdog only watched the setup stages. Now the pump loop beats at least
  every 0.5 s (its read timeout) and the watchdog restarts a pump silent for 5 s. With a test tone
  (`pacat --device=phone_speaker`; needs a UTF-8 locale, else "Invalid client name") the app's
  track played on `AUDIO_DEVICE_OUT_SPEAKER` as usage ALARM at -30 dB (alarm volume 8/15),
  although `dumpsys audio` listed the ALARM stream's default device as hdmi: the app's
  `setPreferredDevice(speaker)` wins.
- **Pointer within a second:** the reveal swipe now runs as soon as Linux is in front on the monitor
  (`ensureLinux` → `Reveal`, polling every 0.2 s for up to 3 s), not at the first mouse movement.
- **Touchpad drag:** tried tap, then touch again and move = drag (laptop style); the user preferred
  the original (touch, hold still 0.5 s, then move), so that is back.
- **Pointer, round 2:** plugging the monitor in after Linux was on the phone, the pointer appeared
  only after the phone rotated (which rebuilds Termux:X11's view). The first swipe likely landed
  while Termux:X11 was still moving to the monitor; the reveal now repeats after 1.5 s and 4 s, and
  the app's status reports `reveal=<count>,<sent|done|cancelled>@<display>`.
- **Touch mode visible:** the key bar's mode key reads TOUCH or POINTER (the bar is rewritten through
  the CHANGE_PREFERENCE broadcast), and switching shows a Linux notification.

## 37. The missing pointer, solved by a real touch through the phone's own adb

Experiments (pointer visibility judged by the user's eyes and screenshots; `screencap` does show
Termux:X11's pointer surface, but only where it is):
- Hidden pointer reproduced without unplugging: Linux to the phone (`touchMode:3`), one direct touch,
  back to the monitor (`touchMode:1`). Only switching modes, or moving between displays without a
  touch, did not hide it.
- Did not bring it back: XTest motion from dockstation-input, toggling the key bar, moving the focus
  with an own activity on the monitor (Termux:X11 then dropped its pointer capture and did not take
  it again), an accessibility gesture with `setDisplayId` (reported completed, yet a one-way swipe
  did not even move Linux's pointer: it never reached Termux:X11).
- Brought it back: `input touchscreen -d <monitor> swipe ...` (a real touch: Termux:X11 gets input
  of its own and the monitor gets the focus), and a phone rotation (Termux:X11 rebuilds its view).
Fix: dockstationd's `reveal_pointer` makes two short swipes (out and back) on the monitor through the
phone's own Wireless debugging (`stream.py check`, as the TV stream): when a monitor connects, and
when the app takes the mouse (request `reveal` via request.py, at most every 5 s). Verified twice:
after a real re-plug, and after the reproduced phone-touch sequence the pointer was visible. Needs
Wireless debugging on; without it nothing changes. The app's status now shows the last mouse event
(`mouse=...,last=<source>@<display>`).

## 38. Touch on the phone without hiding the pointer

Relying on Wireless debugging for the pointer (37) was not acceptable: without it the mouse could
end up unusable. Test with the reveal switched off (`~/.dockstation/no-reveal`): Linux to the phone
in "Simulated touchscreen" (`touchMode:2`), one touch, back to the monitor: the pointer stayed
visible (user's eyes). With "Direct touch" (3) it disappeared in real use and in the reproduction.
So TOUCH now means mode 2 (a touch is a click at that spot, touch and move drags); the reveal stays
as an extra that nothing depends on.
- **Keeping direct touch, tried:** reproduced the hidden pointer with direct touch (confirmed by the
  user), then restarted Termux:X11's window (`am start -f 0x10008000`, NEW_TASK|CLEAR_TASK, what the
  app could do itself). Result: Termux:X11 showed **"X server stalled"** on the monitor although the
  X server answered (`xdpyinfo`); re-showing it did not help. Recovery without touching Linux:
  `am force-stop com.termux.x11` (Android then drops its KeyInterceptor accessibility service: put
  `enabled_accessibility_services` back), then show it again: it reconnected, X and XFCE kept
  running. Only shell can force-stop another app, so this is no fix for the app. Direct touch stays
  out; TOUCH = simulated touchscreen.
- **A swipe on the phone instead (user's idea):** direct touch on the phone (pointer off), switch to
  trackpad while Linux is still on the phone, one swipe on the phone, then Linux to the monitor: the
  pointer was visible there (user's eyes; reveal off). A real touch in trackpad mode is the input
  Termux:X11 waits for, and the state survives the move between displays.

## 39. Linux on the phone: fewer keys (and a size change, undone)

- `displayResolutionMode:scaled` + `displayScale:200` while Linux is on the phone (dockstationd's
  phone profile; `~/.dockstation/phone-scale`): X gets 552x1183 instead of 1116x2480 (minus bars) and
  Termux:X11 enlarges it, so XFCE's panel, buttons, title bars and text are twice as big. The
  monitor profile sets `native`/`100` back. No XFCE settings change, so the monitor is unaffected.
- Key bar: one row (keyboard, Esc, Tab, Ctrl, Alt, arrows, TOUCH) instead of 16 keys in two rows;
  Home/PgUp/PgDn/End are swipe-ups on the arrows, Termux:X11's preferences on TOUCH.
- The 200% size was undone at the user's request: the enlarged picture made text visibly less sharp,
  even with `displayFilteringMode:nearest` (doubled pixels instead of smoothing). Linux is shown at
  the phone's full resolution again (`native`, `100`, `bilinear`); the one-row key bar stays.

## 40. Cast to TV: Chromecast without a TV app or registration

- Goal: our own stream on a Chromecast, nothing installed on the TV, no $5 Cast developer
  registration (only needed for a custom receiver app). Way: the Chromecast's built-in mirroring
  receiver (app `0F5096E8`, "Chrome Mirroring"), which takes a Cast Streaming session (RTP over
  UDP, VP8/Opus, negotiated by OFFER/ANSWER on the Cast channel, TLS port **8009**) from any sender.
  The sender: Google's Open Screen `cast_sender` (BSD), pinned and patched (`debian/cast/`).
- First test from a Mac (Open Screen built there): the standalone sender defaults to port **8010**
  (its own test receiver); a real Chromecast needs `<ip>:8009` (the error was just
  `ConnectionFailed`, an `SSL_connect` "SYSCALL" from a refused TCP connect). A test video played
  smoothly (user's eyes).
- Patch (`openscreen-live.patch`): `live:<ffmpeg device>:<url>` opens an FFmpeg device instead of a
  file (`live:x11grab::0`, `CAST_AUDIO=live:pulse:tv.monitor`); a thread reads, decodes and
  converts (BGR0 → I420, fit into `CAST_SIZE`) and posts frames to the sender's task runner with
  the current time as reference time; frames are dropped while more than two wait. Settings by
  environment: `CAST_THREADS`, `CAST_DELAY_MS`, `CAST_SIZE`, `CAST_FPS`.
- Build: Chromium's toolchain (clang, rust, gn) exists for x86-64 Linux and Mac hosts, not arm64
  Linux, so `debian/cast/build.sh` cross-compiles in an x86-64 container against a Debian 13 arm64
  sysroot made in an arm64 container. Sysroot gotchas: `usr/lib/linux` (the kernel headers in
  `usr/include/aarch64-linux-gnu/asm` are links into it), `usr/lib/ld-linux-aarch64.so.1`, and the
  `/etc/alternatives` links of libblas/liblapack. `use_glib=false` (no GLib in the sysroot).
- Running it: only inside proot. This Termux (Play build) starts every program through Android's
  linker (`/system/bin/linker64`), so a glibc program cannot run natively, neither through its own
  loader (`Could not find a PHDR`: AT_PHDR points at the loader) nor with a patched interpreter
  (Android's linker loads it: "TLS segment is underaligned ... for ARM64 Bionic").
- **proot makes threads slow:** the first live test ran at 3 fps with 6–8 s delay, and the test
  video the same. Measured with ffmpeg in proot: VP8 720p, 150 frames, 1 thread 3.2 s, 4 threads
  18.3 s. With `CAST_THREADS=1`: 21.6 ms encode per frame, no late frames.
- **SysV shared memory:** FFmpeg's x11grab asks for MIT-SHM; proot's SysV IPC emulation then fails
  to start its helper (`error: expected absolute path: "--shm-helper"`) and takes the sender down.
  `proot-distro login --no-sysvipc`: x11grab continues without shared memory (plain GetImage):
  ~19 fps at 1112x2367, ~17–19 fps at 1920x1080.
- Delay: the receiver buffers 400 ms by default; `CAST_DELAY_MS=150` gave 0.14–0.18 s end to end
  (2 late frames of ~300) on home Wi-Fi.
- Discovery (`cast.py`): mDNS `_googlecast._tcp.local` as a legacy unicast query (sent from an
  ordinary port; answers come back unicast, so no multicast reception, which Android filters):
  found the Chromecast in ~2 s from Termux.
- Termux:X11 at the TV's size: `displayResolutionMode custom`, `displayResolutionCustom 1920x1080`,
  `adjustResolution false` (one CHANGE_PREFERENCE broadcast; applied at once, also with the phone
  in portrait). The phone and monitor profiles set `native` back.
- Sound: a null sink `tv` ("TV (Chromecast)") made the default while casting, the sender records
  its monitor. pactl gotcha: PulseAudio's own quotes must be inside the argument
  (`"sink_properties='device.description=\"TV (Chromecast)\"'"`); bash-quoted the module failed
  ("Module initialization failed").

## 41. Black wallpaper after a screen-size change: proot's SysV shared memory

- Symptom (user): the wallpaper turned black after the Cast to TV tests. xfdesktop (wallpaper and
  desktop icons) was gone, with no crash message; its settings were intact.
- Cause: the XFCE log has `error: expected absolute path: "--shm-helper"` again and again: proot's
  System V IPC emulation (on by default) cannot start its helper on this phone, and the program
  asking for SysV shared memory dies. xfdesktop redraws the wallpaper at the new size when Linux
  changes size (1920x1080 for casting and back) and asked for it (MIT-SHM). The cast sender died
  the same way (setup log 40).
- Fix: `proot-distro login --no-sysvipc` for the desktop (desktop.sh), in-session.sh, in-debian.sh
  and cast.sh: shmget then fails normally and X programs draw without MIT-SHM. Restarting
  xfdesktop that way (`proot-distro login ... --no-sysvipc ... -- xfdesktop`) brought the
  wallpaper back without restarting the session.

## 42. Cast to TV with a mouse: slower pointer, 30 fps

- User: with a new Bluetooth mouse (Logitech Pebble M350s) the pointer was too sensitive, and the
  delay made it hard to use.
- The mouse reaches Linux through Termux:X11 (pointer capture on). Its X device "Lorie mouse" has
  no acceleration property (Termux:X11 sends positions), and X's pointer control is not
  implemented there (`xset m` → BadImplementation). The one setting is Termux:X11's
  `capturedPointerSpeedFactor` (%): 60 while casting (`~/.dockstation/cast-pointer-speed`), 100 in
  the phone and monitor profiles.
- Receiver buffer 150 → 100 ms.
- Frame rate: x11grab without shared memory managed ~17–19 fps at 1080p (the whole picture through
  the X socket per frame). Termux:X11 has MIT-SHM **1.2**, where the X server allocates the segment
  and passes a file descriptor (`ShmCreateSegment`): no System V IPC. The patch's own capture
  (`live:xshm::0`, XFixes for the pointer): **30 fps** steady at 1920x1080, grab 1.5–2 ms, BGR0 →
  I420 18 ms, no frames skipped for the encoder.

## 43. Cast to TV: shorter delay (85 ms buffer, libyuv, bounded encoder queue)

- User: much better, a little more responsiveness would help. Statistics now logged every ~10 s
  (`OnStatisticsUpdated` → cast.log), the capture thread every 10 s.
- Conversion BGR0 → I420 at 1080p: swscale 18 ms, **libyuv** `ARGBToI420` (NEON) 7–8 ms.
- Reference time = when the frame was grabbed (was: after conversion).
- Pipeline at 30 fps: capture latency ~13 ms, encode ~30 ms (libvpx adapts its speed to the frame
  time), network ~7 ms. Receiver buffer, late frames: 100 ms 9/595, 85 ms 14/893, 70 ms 51/903.
- 60 fps: one encode thread cannot keep up, the encoder's queue grew and the delay reached 3.5 s.
  The encoder queue now holds at most one waiting frame (newer frames are dropped meanwhile), so
  a slow stretch cannot build up delay.
- Default 30 fps, 85 ms (`~/.dockstation/cast-fps`, `cast-delay-ms`): end to end 80–99 ms for
  887 of 898 frames, 2 late.

## 44. Cast to TV: the audio never arrived; the Chromecast on 2.4 GHz

- With the TV's PC mode on, the user found it much better but saw occasional flickering. The phone
  is on the router's 5 GHz band (5300 MHz, 11ac, 526 Mbps); the Chromecast on its **2.4 GHz** band
  (BSSID ...:1f = 2462 MHz in the phone's scan; the Chromecast's own `/setup/eureka_info` on port
  8008/8443 gives the BSSID and signal -51 dBm, not the band). Same network name for both bands.
- cast.log had grown to 46 MB in 25 minutes. In it: 118,445 "AUDIO Dropping: In-flight duration
  would be too high", 124k "MAX_DURATION_IN_FLIGHT check failed" (audio SSRC), 27k kickstarts;
  audio statistics: `TimeSinceLastReceiverResponseMs` 1,198,720 — the Chromecast had never
  acknowledged one audio frame. Video was fine (0.7 % late).
- Cause: live audio was stamped with the time it reached the sender's main thread; PulseAudio
  delivers in bursts, so the Opus encoder saw "audio gap ... skipping ahead" and "Reference time
  went *backwards*", and the receiver took none of it. Fix: reference times from the device's
  own timestamps (pts) anchored to the clock, re-anchored only when 200 ms off. After: the audio
  receiver answers within 14 ms, 9 of 1046 packets resent, no late frames.
- cast.sh filters the per-packet lines (kickstarts, resends, drops, in-flight checks) out of
  cast.log.

## 45. Updates without reinstalling

- Dockstation is spread over: Termux scripts (`~/dockstation`), Linux's setup (Debian, from
  `install-desktop.sh`), Cast to TV's sender (`/usr/local/bin` in Debian), the app, and the TV app.
  Until now each needed the computer (`push`, `install-app.sh`, `build.sh --install`).
- A release now carries three files: `dockstation-<v>.tar.gz` (what `push` copies,
  `android/lib.sh dock_stage`, with `VERSION`), `dockstation-<v>.apk`, `dockstation-cast-sender`
  (`android/release.sh`; it refuses a sender older than `openscreen-live.patch`,
  `out/dockstation-cast-sender.source`). The phone checks each against GitHub's SHA-256.
- The user found an "update available" notification invasive. First try: a dynamic shortcut
  **Update to <v>** in the icon's long-press menu. This launcher (RedMagic) shows only four
  entries (`maxShortcutsPerActivity` is 15), so Cast to TV disappeared while an update waited:
  not acceptable. Now: an **Update Dockstation to <v>** bar at the top of the Touchpad screen
  (long-press → Touchpad), only while an update waits; `update.py check` (dockstationd, about once
  a day) sets it through CommandReceiver (`update`, only with the app's token; kept in Prefs).
- `update.py apply`: downloads and checks everything first; swaps `~/dockstation` (old one kept as
  `~/dockstation.old`, rename so running scripts keep their files); `dockstationd.sh restart` (only
  dockstationd and request.py; the shown monitor is handed over in `~/.dockstation/restart-shown`
  so Linux is not shown again over Android); back to the old scripts if the new dockstationd or its
  request listener does not run within 20 s; Cast sender and its libraries (`cast-libs.txt`) only
  if changed and installed; `install-desktop.sh` only if it or the Debian scripts changed.
- The app: Termux cannot install apps, so `update.py` sends `install` (URL, SHA-256, version); the
  app downloads it itself (only from this repo's release downloads), checks the hash, that it is
  app.dockstation and newer, and hands it to `PackageInstaller`; Android asks "Update this app?"
  (REQUEST_INSTALL_PACKAGES, allowed by `install-app.sh` with `appops`). The non-exported
  InstallStatusReceiver opens that question (the app may open screens from the background:
  "Display over other apps"). After the update `MY_PACKAGE_REPLACED` puts the accessibility
  service back.
- Tested 0.19 → 0.20 from the Touchpad bar: scripts swapped and dockstationd restarted in 6 s;
  Android offered a Play Protect scan, then RedMagic asked for the fingerprint, then the app was
  0.20 with its accessibility service on. `update.py rollback` and a second `apply` (with the
  installed cast sender altered on purpose) also worked: the sender was replaced and its
  libraries checked (~1.5 min, mostly the 10 MB download).

## 46. Cast to TV: choose the TV

- Cast to TV started with the first Chromecast found (the last used first) without asking. Now the
  long-press entry opens a picker (CastPickerActivity, a dialog): request.py answers `casts` with
  cast.py's list (or `casting <ip> <name>` while casting: the entry then stops it, as before), the
  person picks one, and the app sends `cast <ip> <name>` (request.py checks the address and keeps
  only letters, digits, spaces and `.()'&+-` of the name) to dockstationd's `toggle_cast ip name`.
  "No TV found on this Wi-Fi" when the list is empty. The app reads the whole answer now (it read
  64 bytes).
- Tested on eduroam (no Chromecast: "No TV found") and with a stand-in cast.py listing two TVs
  (both shown). Casting to the chosen TV at home: to be confirmed.

## 47. A second phone, set up from Windows: RedMagic 7 Pro, Android 12

- Set up by following AGENTS.md from a Windows 11 computer (Git Bash) over Wi-Fi adb. Termux and
  its add-ons from GitHub. Entries 48–54 are what came up; each fix is its own pull request.

## 48. Windows: every ssh command failed (shared connection)

- `android/termux.sh` printed `mux_client_request_session: read from master failed` and
  `Failed to connect to new control master`; nothing ran on the phone. Git Bash's ssh starts the
  shared connection (ControlMaster) but cannot reach it through its socket.
- Fix (PR #1): on Git Bash, MSYS and Cygwin, lib.sh connects without a shared connection and with
  no socket path, so an old socket is not tried either. macOS and Linux unchanged.

## 49. install-desktop.sh stopped with exit code 141

- `yes | pkg install …` under `pipefail`: `yes` dies of SIGPIPE once pkg is done, and the script
  stopped before making the Debian container.
- Fix (PR #2): `pkg install -y -o Dpkg::Options::=--force-confold` (a config file changed on the
  phone is kept; `yes` used to replace it).

## 50. settings.sh revert would set another phone's values

- The baseline column is this list's first phone. On the RedMagic, desktop mode and freeform were
  unset, `stay_on_while_plugged_in` 7, the freezer unset: revert would have turned desktop mode
  and floating windows on and set Stay awake to 0. `status` printed `Invalid command:
  get_sync_disabled_for_tests` (Android 12 has no such command; `set_sync_…` works).
- Fix (PR #3): the first `apply` saves the phone's own values on the phone
  (`/data/local/tmp/dockstation-settings-before`); `revert` restores them, else the list.
- Under Git Bash, an adb argument starting with `/` becomes a Windows path
  (`C:/Program Files/Git/data/…`): pass phone paths inside the command string.

## 51. The TOUCH/POINTER key did nothing, then took 1.6 s

- Termux:X11 answers CHANGE_PREFERENCE with "Done" and result code 2; `am` exits with that 2, so
  `x11_set` failed every time, `x11_profile_now` was never `phone`, and the key logged
  `touchmode: only for Linux on the phone screen`.
- Once that worked, a switch took ~1.6 s: `am` starts a Java process (~1.4 s); each helper program
  costs ~30 ms on this phone and the toggle started about eight.
- Fix (PR #4): success = Termux:X11's answer; the broadcast through `cmd activity broadcast
  --user <n>` (40–70 ms; `am` as the fallback), no helper programs in the toggle, and the Linux
  side writes to the FIFO opened read-write (no `timeout`, no second shell). The label shows
  0.14–0.27 s after the touch. Termux:X11 itself waits 100 ms before applying any setting
  (`MainActivity.onPreferencesChanged`); not changed here.

## 52. Nothing started after a reboot behind the lock screen

- The app opening Termux at boot did nothing while the lock screen showed (Android 12): no
  dockstationd, no sshd until Termux was opened by hand. Termux:Boot (from GitHub, like Termux)
  with a script running `dockstationd.sh ensure` started it within ~40 s, still locked.
- Then, some time later, `dockstation touchmode` in Linux said `dockstationd is not running` and
  new X programs could not start: with no session left, Termux stops its service and empties
  `$PREFIX/tmp` (dockstationd's FIFO, the X server's socket).
- Fix (PR #5): install writes `~/.termux/boot/10-dockstation`, which ends in `exec sleep infinity`
  so the service stays; dockstationd makes the FIFO again if it is gone.

## 53. Black area for 1–2 s after rotating or closing the keyboard

- XFCE's default wallpaper (`/usr/share/backgrounds/xfce/xfce-x.svg`) is drawn again from scratch
  by xfdesktop at each size change: 2.1 s of CPU through proot. Turning upright: lower 58% black
  for 2.4 s; closing the keyboard: ~1.1 s.
- Fix (PR #6): install renders it once as a 2400×1350 PNG (`rsvg-convert`); the login setup uses
  it where the default is still set. Black gone after 0.8 s (upright) and 0.4–0.7 s (keyboard).
- xfdesktop 4.20 keeps the wallpaper per RandR monitor name: `monitorbuiltin` for Termux:X11,
  not `monitor0`.

## 54. Android 12: pointer stutters in POINTER mode; no mouse takeover

- With Termux:X11 built after 15 Nov 2026 (commit `cdfd3f9`: the cursor is its own SurfaceView,
  moved with `setTranslation`), the pointer on Android 12 hardly moves: 0–6 frames drawn in a 3 s
  swipe. The build of 12 Nov (`488dbbd`, from the project's GitHub Actions) draws ~86 frames/s.
  Android 14 and newer are not affected. Not fixed here: install that build on Android 12 and
  don't update Termux:X11.
- `mouse=unsupported` in the app's status on Android 12: taking the mouse needs Android 14
  (`setObservedMotionEventSources`). After plugging in, the mouse can stay on the phone's screen.
- Not on this phone's Android: RedMagic's "Apps AI-control" (Known problems); the battery
  setting that matters is set by `settings.sh apply`.
