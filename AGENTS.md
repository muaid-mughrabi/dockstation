# Installing Dockstation — instructions for AI coding agents

You are helping a person turn their Android phone into a pocket PC with Dockstation (see
`README.md` for what it is). You run on their computer, with `adb` access to the phone. Follow the
steps in order; run each **Verify** check before moving on. Explain what you do in plain words —
the person may not be technical.

## Ground rules

- **Ask before changing system settings.** Step 8 changes developer settings and battery
  behaviour phone-wide. Show the person the table in `README.md` ("What Android needed changing")
  and get a yes. Everything is reversible with `android/settings.sh revert`.
- **Never wipe or reset Termux** or delete files in it without asking: people keep their own
  work there.
- **Don't fill in personal data.** Ask for the Linux user name; don't copy names, emails or
  phone details into commits, logs or web requests.
- **The phone is in use.** Some steps type into Termux on the phone screen or briefly change
  what the monitor shows: tell the person before, and ask them not to touch the phone meanwhile.
- **Don't guess when something fails.** Use the checks and the "Known problems" table below;
  `docs/setup-log.md` records every pitfall met so far and how it was fixed.

## What the person must do by hand

1. **Developer options**: Settings › About phone › tap *Build number* 7 times.
2. **Connect the phone to the computer** (needed only for setup):
   - *USB*: Developer options › *USB debugging* on, plug in, accept the prompt. Or
   - *Wi-Fi*: Developer options › *Wireless debugging* on (same Wi-Fi as the computer); tap
     *Pair device with pairing code*, then you run `adb pair <ip>:<pairing-port>` and ask the person
     for the 6-digit code (never guess it).
3. **Install Termux** (from F-Droid, GitHub or Google Play) and **open it once**; wait for the
   `$` prompt (first start unpacks its base system).
4. Have the **monitor, keyboard and mouse** ready. The phone needs USB-C video output
   (DisplayPort alt mode) — or Miracast, see `README.md`.
5. On **Android 13+**, if the accessibility step fails: Settings › Apps › Dockstation › ⋮ ›
   *Allow restricted settings* (needed for apps installed from outside the Play Store).

## Computer requirements

`adb` (Android platform-tools), `ssh`/`scp`, `curl`, `python3` (3.9+), `bash`. All scripts are in
`android/` and run on the computer; they work over USB or Wi-Fi. If several phones are attached,
set `DOCKSTATION_SERIAL=<adb serial>`.

## Steps

### 1. Find the phone
```
android/connect.sh
```
**Verify:** prints one adb serial; `adb -s <serial> shell getprop ro.build.version.release`
shows Android 14 or newer (Android 12–13 may work; untested).

### 2. SSH into Termux
```
android/bootstrap-termux.sh
```
Types one command into Termux on the phone (installs and starts its SSH server, authorises a
dedicated key `~/.ssh/dockstation_ed25519`). Tell the person first; the phone must be unlocked.
**Verify:** ends with `Termux SSH ready`; `android/termux.sh 'echo ok'` prints `ok`.

### 3. Copy the scripts to the phone
```
android/termux.sh push
```
**Verify:** lists `desktop.sh dockstationd.sh install-desktop.sh …` (in `~/dockstation`).

### 4. Install Termux:X11
```
android/install-termux-x11.sh
```
Downloads the official release and checks GitHub's SHA-256 before installing.
**Verify:** `Checksum OK` and `Success`.

### 5. Install the Linux desktop (10–20 minutes, ~1.5 GB download)
Ask the person which **Linux user name** they want (lowercase, e.g. `alex`). Then:
```
android/termux.sh '~/dockstation/install-desktop.sh <user> > ~/install-desktop.log 2>&1; echo exit=$?'
```
For long runs you may start it detached and poll instead:
`android/termux.sh 'setsid nohup ~/dockstation/install-desktop.sh <user> > ~/install-desktop.log 2>&1 &'`
then check `tail ~/install-desktop.log` until it prints `Desktop installed for user`.
**Verify:** `android/termux.sh 'tail -1 ~/install-desktop.log'` →
`Desktop installed for user '<user>'`.

Optional browser: `android/termux.sh 'proot-distro login --isolated --shared-tmp -e LINUX_USER=<user> debian -- bash -s < ~/dockstation/apps/brave.sh'`
(Brave, arm64, with the flags proot needs; becomes the default browser).

Optional GPU (~30 min, builds Mesa): `android/termux.sh 'proot-distro login --isolated debian -- bash -s < ~/dockstation/debian-gpu-turnip.sh'`
**Verify:** it ends with `GPU ready`; with the desktop running, `turnip glxinfo -B` inside Linux names
`Turnip Adreno`. Brave then uses the GPU on its next start.

Optional Blender (needs the GPU step; without it Blender cannot start here):
`android/termux.sh 'proot-distro login --isolated --shared-tmp debian -- bash -s < ~/dockstation/apps/blender.sh'`

### 6. Termux:X11 preferences
```
android/termux.sh 'timeout 30 ~/dockstation/x11-prefs.sh'
```
**Verify:** prints `Done`. (Full screen, no touch key bar, mouse capture, no Android keyboard
toolbar over Linux.)

### 7. Install the Dockstation app
```
android/install-app.sh
```
Downloads the latest [release](https://github.com/muaid-mughrabi/dockstation/releases) APK,
checks GitHub's SHA-256, installs it, allows *Display over other apps*, and runs step 8.
To build from source on the phone instead (needs ~300 MB of build tools):
`android/termux.sh 'yes | pkg install aapt2 d8 apksigner zipalign zip unzip openjdk-21 curl'`
then `android/install-app.sh --build`. Release and self-built APKs are signed differently:
switching between them needs `adb uninstall app.dockstation` first.
**Verify:** last line shows `data="service=running …"`.

### 8. Android settings (ask first — see Ground rules)
Already run by `install-app.sh`; on its own: `android/settings.sh apply`, check with
`android/settings.sh status`. Undo: `android/settings.sh revert`.

### 9. Start automatically
```
android/termux.sh 'grep -q ">>> dockstation >>>" ~/.bashrc 2>/dev/null || cat ~/dockstation/bashrc-snippet.sh >> ~/.bashrc'
android/termux.sh '~/dockstation/dockstationd.sh ensure; sleep 10; ~/dockstation/dockstationd.sh status'
```
**Verify:** `running (pid …)`. With the monitor plugged in, the log shows
`monitor connected (display N): starting desktop`.

### 10. Check with the person
Ask them to plug in the monitor (if not already) and confirm:
1. The Linux desktop appears full screen within ~10 s.
2. Mouse and keyboard work on it; one mouse pointer.
3. The dock's phone button (or Ctrl+Alt+A) switches the monitor to Android; *Linux Desktop* in
   Android's app drawer switches back.
4. Using the phone (touch, on-screen keyboard) works while the external keyboard still types
   into Linux.

Screenshot of the monitor for yourself:
`adb -s <serial> shell screencap -d <physical-display-id> -p > monitor.png` (the id is the number
in `uniqueId "local:<id>"` of the `type EXTERNAL` line in `adb shell cmd display get-displays`).

### 11. Optional: the desktop on a TV over Wi-Fi
For an Android TV / Google TV on the same Wi-Fi (sharper and smoother than Miracast, which lets
the TV choose the resolution). Needs the app build tools from step 7. Ask the person to:
- turn on the TV's Developer options (Settings › System › About › tap *Android TV OS build* 7
  times) and *Wireless debugging*, then pair it with the computer: `adb pair <tv-ip>:<port>` with
  the code the TV shows, and `adb connect <tv-ip>:<port>`;
- open *Pair device with pairing code* in the **phone's** Wireless debugging settings and read you
  the port and the code (Termux pairs with the phone's own Wireless debugging, once).

```
android/install-tv.sh
```
It asks for the phone's pairing port and code (or set `DOCKSTATION_PAIR="<port> <code>"`).
**Verify:** `stream.py check` prints `127.0.0.1:<port>`; *Dockstation Screen* opens on the TV and
shows the Linux desktop within ~15 s; a keyboard and mouse plugged into the TV control it.
Wireless debugging must stay on for the stream (Android may turn it off on another Wi-Fi network).

### 12. Optional: Cast to TV (Chromecast)
The Linux desktop on a Chromecast on the same Wi-Fi: nothing to install on the TV, no Wireless
debugging. Needs Docker on the computer (Docker Desktop on a Mac); the first build downloads ~3 GB
and takes 20–40 minutes (kept in the Docker volume `dockstation-cast` for rebuilds).
```
debian/cast/build.sh --install
```
**Verify:** it ends with `installed` and `libraries ok`; on the phone (no monitor), long-press
**Dockstation** → **Cast to TV** → the TV in the list: within ~10 s the TV shows the Linux desktop at 1920×1080, and
`android/termux.sh '~/dockstation/cast.sh status && echo casting'` prints `casting`. The log is
`~/.dockstation/cast.log`. **Cast to TV** again stops it.

## Checking state

| What | Command |
|---|---|
| Desktop parts | `android/termux.sh '~/dockstation/desktop.sh status'` |
| Background helper | `android/termux.sh '~/dockstation/dockstationd.sh status'` (log: `~/.dockstation/dockstationd.log`) |
| App (some phones hide app logs) | `adb shell am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND --es cmd status` |
| Android settings | `android/settings.sh status` |
| TV stream | `android/termux.sh 'tail ~/.dockstation/stream.log; ~/dockstation/stream.py check'` |
| Termux frozen? | `adb shell dumpsys activity processes com.termux \| grep isFrozen` |

## Known problems

| Symptom | Cause → fix |
|---|---|
| SSH stops answering, desktop freezes | Manufacturer app freezer froze Termux → `cached_apps_freezer=disabled` (in `settings.sh apply`) |
| Desktop/processes vanish, Termux shows `[Process completed (signal 9)]` | Phantom process killer → `settings.sh apply`; then restart sshd in Termux and `desktop.sh start` |
| Monitor black | Phone slept → *Stay awake* (in `settings.sh apply`) |
| Linux view is a small window / wrong size | Floating windows on → `settings.sh apply` (turns them off) |
| Termux (and Linux) gone some minutes after the screen locked; `exit-info` says FORCE STOP from system | RedMagic/ZTE "Apps AI-control": Settings › Battery › Apps AI-control › Termux, Termux:X11, Dockstation › all three = Allowed (UI only) |
| Picture for a moment, then black / "no signal"; display id grows every minute in `dockstationd.log` | The USB-C HDMI dongle drops the link (seen with one dongle, not another): try another dongle or cable |
| Picture frozen, only the pointer moves | Viewer lost the X server after a restart → `adb shell am force-stop com.termux.x11`, then `am broadcast … --es cmd linux` |
| Mouse on the phone after plugging in | App ≥ 0.14 takes it over automatically (status `mouse=taken`); needs `hidden_api_policy=1` from `settings.sh apply` (status `mouse=unsupported` without). Status `service=not-running`: Android dropped the accessibility service after a force stop; app ≥ 0.16 restores it itself (needs `install-app.sh`'s grant), else `settings.sh apply` |
| App's accessibility service off after an update | Run `android/install-app.sh` (re-applies it) |
| XFCE panel empty, settings don't apply | D-Bus under proot → fixed by `debian/provision.sh` (re-run `install-desktop.sh`) |
| XFCE never finishes starting | OpenGL DRI3 hang → `LIBGL_DRI3_DISABLE=1` (set by `provision.sh`) |
| `pkill -f <pattern>` over SSH kills your own session | The pattern matched your command line; use `pkill -f "[p]attern"` |
| App build: `d8` NullPointerException | Inner/anonymous classes or lambdas → static nested classes only |
| TV: "Wireless debugging is off" | Turn it on (phone, same Wi-Fi). If `stream.py check` still fails, pair again: `adb pair 127.0.0.1:<port> <code>` in Termux |
| Nothing started after a reboot while the phone was locked | The app's opening of Termux at boot is blocked behind the lock screen (seen on Android 12) → install Termux:Boot from where Termux came from (GitHub, F-Droid) and open it once; install-desktop.sh wrote its script (setup log 52) |
| Android 12: pointer barely moves or jumps in POINTER mode | Termux:X11 builds after commit `cdfd3f9` (15 Nov 2026) → install the 12 Nov build `488dbbd` from Termux:X11's GitHub Actions and don't update it (setup log 54) |

## Updating

Phones with app 0.20 or newer update themselves: long-press **Dockstation** → **Touchpad** →
**Update Dockstation to …** at the top (shown only while a newer release exists;
`termux/update.py`, README "Updates"). From the computer:
`android/termux.sh '~/dockstation/update.py apply'` (log `~/.dockstation/update.log`).

By hand (older phones, or unreleased changes): `git pull`, then `android/termux.sh push`; re-run
`android/install-app.sh` for a new app release, and `install-desktop.sh <user>` if `debian/` changed
(safe to re-run). Restart the helper: `android/termux.sh '~/dockstation/dockstationd.sh restart'`.

Publishing a release (maintainers): raise `versionCode`/`versionName` in `app/AndroidManifest.xml`,
commit and push, then `android/release.sh` (the bundle, the app built on the phone with the
release key, and the cast sender; `--dry-run` builds without publishing).

## Undo

`android/settings.sh revert`; uninstall the Dockstation app and Termux:X11; in Termux remove
`~/dockstation`, `~/.dockstation` and the `dockstation` block in `~/.bashrc`;
`proot-distro remove debian`.
