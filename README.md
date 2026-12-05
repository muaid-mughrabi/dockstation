<p align="center">
  <img src="docs/images/dockstation_banner.png" alt="Dockstation: your Android phone is a full Linux PC, on any screen or none. No root, no VM; Debian + XFCE; runs on the GPU; cast to TV; phone as touchpad; always-on" width="100%">
</p>

# Dockstation

Turn your phone into a pocket PC: plug it into a monitor over USB-C and get a real Linux
desktop with overlapping, resizable windows, while the phone itself stays a normal phone. No root
needed. Inspired by Samsung DeX.

**Write-up:** [Is That an Agent in Your Pocket?](https://muaid-mughrabi.github.io/blog/2026/agent-in-my-pocket/)
— how this was built with Claude Code, and what the phone can do now.

https://github.com/user-attachments/assets/96d5e173-7c09-45e9-9b94-7a0e09898735

> **AI agents:** if you were asked to install or set up Dockstation on a phone, follow
> [`AGENTS.md`](AGENTS.md) step by step — it lists what to ask the person first, the exact
> commands with a check after each, and known problems. Don't improvise the setup.

- **Linux on the monitor**: Debian 13 + XFCE + Brave, running inside Termux (no root, no VM).
- **Phone stays usable**: touch and the on-screen keyboard keep working on the phone, while the
  external keyboard and mouse keep working on the Linux desktop.
- **Android one click away**: switch the monitor to Android's own desktop and back.
- **Plug and play**: plugging in the monitor starts everything; works after a reboot without a
  computer.

![Linux desktop on a 27" monitor, driven by the phone: Brave, a terminal and the file manager](docs/screenshots/desktop.jpg)
*The phone's Linux desktop on a 2560×1440 monitor: Brave, a terminal showing the phone's hardware,
and the file manager — overlapping, resizable windows.*

## Daily use

| You want to… | Do this |
|---|---|
| Know the icon | The app has one icon, **Dockstation**. Tap: Linux on the monitor plus the phone as its touchpad (monitor connected), or Linux on the phone (no monitor). Long-press: **Linux files**, **Linux desktop**, **Touchpad**, **Cast to TV**. |
| Use the desktop | Plug the phone into the monitor. The Linux desktop starts and appears full screen (a few seconds). |
| Use the phone at the same time | Just use it. Touch and the on-screen keyboard work on the phone; the external keyboard keeps typing into Linux and the mouse stays on the monitor. Clicking on the monitor makes it the active screen again. |
| Use the monitor without a keyboard or mouse | The phone becomes touchpad and keyboard: it opens by itself when you plug in a monitor with no keyboard or mouse connected, or tap the **Dockstation** icon on the phone while a monitor is connected. One finger moves the pointer, tap = click, two fingers scroll (two-finger tap = right click), hold still then move = drag. **⌨** opens Android's keyboard, which types into Linux (any language); Esc, Tab, Ctrl, Alt, Super, Home/End and arrows are on the key rows (Ctrl/Alt/Super stay held for the next key or click). |
| Use the external keyboard for the phone instead | Swipe down on the phone → switch off the **Monitor input** quick-settings tile. Switch it on again to return to normal. |
| Switch the monitor to Android | Click the **Android** (phone) button at the end of the dock, or press **Ctrl+Alt+A**. Linux keeps running. Android apps open full screen there. |
| Switch back to Linux | On Android's monitor desktop, open the app drawer (round button) → **Dockstation**. |
| Play sound on the phone instead of the monitor | Click the sound icon in Linux's panel and pick **Phone speaker** (or **Android output** for the monitor, Bluetooth or headphones). The phone speaker's loudness follows Android's **alarm volume** (Android mutes media on the speaker while a monitor is connected). |
| Install Blender | Needs the GPU step first (see `AGENTS.md`): `android/termux.sh 'proot-distro login --isolated --shared-tmp debian -- bash -s < ~/dockstation/apps/blender.sh'` |
| Install VS Code | `android/termux.sh 'proot-distro login --isolated --shared-tmp -e LINUX_USER=<user> debian -- bash -s < ~/dockstation/apps/vscode.sh'` |
| Use Linux on the phone itself | Tap **Dockstation** on the phone (no monitor connected). It starts Linux if it was stopped (a few seconds; Termux:X11 says "Not connected" meanwhile) and shows the desktop on the phone screen. Touch works directly (tap where you mean). One key row at the bottom: **keyboard** (opens Android's keyboard, which types into Linux), Esc, Tab, Ctrl, Alt, arrows (swipe up on them for Home, PgUp, PgDn, End). Swipe down to hide or show the row. The bar's **TOUCH** key switches between touch (tap = click where you tap, touch and move = drag) and a pointer you steer like on a touchpad (remembered; swipe up on it for Termux:X11's preferences). |
| Show Linux on a Chromecast | Long-press **Dockstation** → **Cast to TV**, then pick the TV from the list (the Chromecasts on this Wi-Fi, the last one used first; no monitor connected). Linux switches to 1920×1080 and plays on the TV with sound; the phone shows it small and stays its touch screen and keyboard. **Cast to TV** again stops it (Linux goes back to the phone's size, sound to its previous output). See [Chromecast](#wireless-instead-of-usb-c). |
| Open Linux files in Android apps | Long-press the **Dockstation** icon → **Linux files** → **Linux**. See [Linux files on Android](#linux-files-on-android). |
| Stop using the monitor | Unplug. Playing media pauses (like unplugging headphones); Linux keeps running with apps open; the phone returns to its home screen. |
| After a phone reboot | Nothing: the Dockstation app opens Termux once at boot, which starts everything. Behind a lock screen some phones don't let it (seen on Android 12): with Termux from GitHub or F-Droid, install **Termux:Boot** from the same place and open it once; it starts everything at boot, locked or not. |
| Update Dockstation | When a new version is out, long-press **Dockstation** → **Touchpad**: a bar **Update Dockstation to …** is at the top (only then; no notifications). It updates the scripts, Linux's setup and Cast to TV, keeps the desktop running, and Android then asks to update the app (**Update**). The phone looks about once a day ([updates](#updates)). |

![VS Code and htop side by side on the phone's Linux desktop](docs/screenshots/coding-vscode.jpg)
*Real desktop software runs natively on the phone's ARM CPU: VS Code editing this repository (its
built-in terminal shows the git history and the phone's 8 cores and memory), snapped side by side
with htop.*

## What you need

- An Android phone (Android 14 or newer) with **video output over USB-C** (DisplayPort alt mode) —
  or a Miracast-capable phone, see below — and a monitor, keyboard and mouse.
- About 6 GB of free storage.
- No root.

### Is the Dockstation app standalone?

No. The heavy lifting is done by existing open-source apps, and Dockstation ties them together:

| Component | Role |
|---|---|
| [Termux](https://termux.dev) | Linux environment on Android; runs the background helper `dockstationd` |
| [Termux:X11](https://github.com/termux/termux-x11) | Shows the Linux desktop (X11) on the screen |
| Debian 13 via `proot-distro` | The Linux distribution (XFCE, Brave, …) inside Termux |
| **Dockstation app** (this repo, `app/`; ready-made APK under [Releases](https://github.com/muaid-mughrabi/dockstation/releases)) | Opens Linux or Android on the monitor, starts everything at boot, keeps the keyboard on the monitor |

### Does it need developer mode?

It needs Android's **Developer options menu** — but **not a computer, root or USB debugging**.
Every switch can be flipped on the phone itself (Settings › About phone › tap *Build number* 7
times to show the menu):

| Developer option | Needed for |
|---|---|
| Force desktop mode | The monitor shows its own desktop instead of mirroring the phone |
| Disable child process restrictions | Android 14+ otherwise kills Linux's processes (more than 32) |
| Suspend execution for cached apps → off | Some manufacturers (e.g. ZTE/Nubia) otherwise freeze Termux |
| Enable freeform windows → off | Keeps the Linux view from shrinking into a small window |
| Stay awake | The monitor goes black when the phone sleeps |

Everything else is ordinary settings: *Display over other apps* and *Accessibility* for the
Dockstation app (on Android 13+, first tap *Allow restricted settings* in its app info, because
it is installed from outside the Play Store), and *Battery › Unrestricted* for Termux,
Termux:X11 and Dockstation.

The setup scripts in this repo drive these steps from a computer over adb (USB or Wi-Fi), so an
agent or a person can install everything in one session — see [`AGENTS.md`](AGENTS.md). A
phone-only installer is planned.

## Wireless instead of USB-C

**TV stream (Android TV / Google TV).** The Dockstation Screen app on the TV asks the phone for a
desktop of the TV's size (1920×1080 by default). The phone creates a virtual screen of that size,
shows Linux on it and streams it over the home Wi-Fi, hardware-encoded, with sound; keyboard and
mouse plug into the TV. The phone stays fully usable. Set up from a computer with
`android/install-tv.sh` (needs Wireless debugging on the phone and on the TV; the phone pairs with
its own Wireless debugging once, which lets it create the virtual screen). Uses the
[scrcpy](https://github.com/Genymobile/scrcpy) server (Apache-2.0), downloaded checksum-pinned.
*(New: works with a Google TV; sound and lag still to be checked.)*

**Miracast.** Android treats a Miracast wireless display as a second screen like the USB-C
monitor, and Dockstation detects it too (`type WIFI`): start it from Android's **Cast / Wireless
display** settings with a Miracast receiver (many smart TVs, a Windows PC's "Wireless Display" app,
dongles). But the receiver picks the resolution: the TV tested here announces 640×480 as its
preferred mode and the phone follows, so the desktop was blurry and oversized. Expect some lag too.

**Chromecast (Cast to TV).** Long-press the **Dockstation** icon → **Cast to TV** → pick the TV (again:
stop). The phone lists the Chromecasts on the Wi-Fi and plays the Linux desktop on the chosen one at 1920×1080, with
sound; the phone shows the same desktop small and is its touch screen and keyboard (or use a
Bluetooth keyboard and mouse). Nothing is installed on the TV and no Google registration is
needed: the Chromecast's built-in mirroring receiver (what Chrome's *Cast tab* uses) receives a
stream from Google's [Open Screen](https://chromium.googlesource.com/openscreen) sender (BSD), which
runs in Linux on the phone, captures the X screen and the "TV" sound output and encodes them on
the CPU (VP8, Opus). Measured: 30 fps at 1920×1080, ~0.09 s from phone to TV (plus the TV's
own picture processing: its *Game* mode, if it has one, makes that shorter). A mouse moves
slower while casting (60 %, easier to aim with the delay; `~/.dockstation/cast-pointer-speed`).
Not while a monitor is connected. Installed separately (a computer with Docker builds the sender):
`debian/cast/build.sh --install`, see `AGENTS.md`. *(New: tested with one Chromecast.)*

## Smooth YouTube

Browsers inside Linux decode video on the CPU and cannot use the GPU; YouTube in Brave manages
~16 fps. **Ctrl+Alt+P** (or *Play in video player* in the menu) hands the tab's video to mpv
running natively on the phone with its **hardware video decoder**: 1080p60 at 60 fps, opened at the
same position, sound through Linux's audio output. Needs `pkg install mpv-x` (x11-repo) and a
current `yt-dlp` (`pip install -U yt-dlp`) in Termux.

## Linux files on Android

The Dockstation icon's long-press shortcut **Linux files** opens Android's built-in Files app on Termux's files; there,
**Linux** is your Linux home folder (a link made by `install-desktop.sh`). The same view is in the
"open file" screen of any app (☰ → Termux → Linux); some phones give the Files app no icon of its
own, and makers' file managers cannot show Termux. Open, edit or share Linux files with Android
apps; VS Code and the other Linux programs see the same files. (Termux's search in Files does not
look inside it.)

## Always on (Linux in the background)

Dockstation's first use case is docking: Linux runs while a monitor is connected. Linux can also
stay up all the time, with the screen off and nothing plugged in, for servers other machines reach
(a remote-development backend, a sync or code server). Put a script in `~/.dockstation/services/`
(commands `status`, `start`, `stop`, optionally `busy`; see `termux/dockstationd.sh`) and dockstationd
keeps it running. Undocked, the phone's CPU may sleep; a line `# awake-when-busy` keeps it awake only
while the script's `busy` says it is working (e.g. an agent running a task), `# keep-awake` always
(costs battery). `echo 10 > ~/.dockstation/desktop-idle-minutes` stops the desktop (XFCE and its apps)
once nobody used it for 10 minutes: no monitor, no touch, key or mouse input, nothing playing. That
frees memory and battery; services keep running, and the **Dockstation** icon starts it again.
On RedMagic/ZTE phones also set Settings › Battery › **Apps AI-control** › Termux, Termux:X11 and
Dockstation to *Allowed* (auto-start, secondary launch, background running), or the phone stops
Termux a few minutes after the screen locks. `~/.dockstation/hostname` gives Linux a hostname
other than "localhost".

Linux sees none of the phone's storage by default. To share single folders, list them in
`~/.dockstation/shared-folders`, one per line: the folder in phone storage, then where it appears in
Linux, e.g. `Documents/Obsidian ~/Documents/Vaults`. Only those folders appear (read and write), in the
desktop, `in-debian.sh` and services; Termux needs storage access (`termux-setup-storage`). Restart
the desktop or service after a change.

## Updates

About once a day the background helper asks GitHub whether there is a newer
[release](https://github.com/muaid-mughrabi/dockstation/releases); nothing is shown except an
**Update Dockstation to …** bar at the top of the app's **Touchpad** screen (long-press
**Dockstation** → **Touchpad**). Not in the long-press menu: launchers show four entries there, so
it would push one out. Tapping the bar (`termux/update.py`):

| Part | What happens |
|---|---|
| Termux scripts (`~/dockstation`) | Swapped for the new ones; the previous ones stay in `~/dockstation.old` and come back by themselves if the new helper does not start (or: `~/dockstation/update.py rollback`) |
| Background helper | Restarted; the desktop, a cast, the monitor and your services carry on |
| Linux's setup | `install-desktop.sh` runs again, only if it changed (minutes) |
| Cast to TV's sender | Replaced, only if it changed and Cast to TV is installed |
| The app | Downloaded by the app itself; Android asks "Update this app?" (some phones first offer a Play Protect scan, or want a fingerprint, as for any app from outside the Play Store) |

Every file is checked against the SHA-256 that GitHub lists for it. Log:
`~/.dockstation/update.log`. No daily check: `touch ~/.dockstation/no-update-check`. Termux,
Termux:X11 and Debian's own packages update as before (Play Store, `install-termux-x11.sh`, `apt`).

## How it works

```
 Monitor (USB-C, or Miracast)
 ├─ Termux:X11 app, full screen  ← shows the Linux desktop
 │   └─ X server :0 (termux-x11) ← runs in Termux
 │       └─ Debian 13 (proot-distro, isolated) + XFCE + Brave
 │           └─ dockstation-input ← injects forwarded keyboard/mouse (XTest, 127.0.0.1, token)
 └─ Android's own monitor desktop (when switched to Android)

 Termux:  dockstationd ── watches for the monitor (cmd display), starts the desktop, keeps sshd up,
                     │    takes "switch" requests from Linux via /tmp/dockstation.cmd (FIFO)
                     │    and from the app via request.py (127.0.0.1:47813, token)
                     └─▶ am broadcast ─▶ Dockstation app (app/)
                                          ├─ opens Linux or Android on the monitor
                                          ├─ opens Termux at boot (starts dockstationd)
                                          └─ InputRouterService: while the phone has focus and
                                             Linux is on the monitor, sends the external keyboard
                                             to dockstation-input (the mouse stays on the monitor
                                             by itself)
```

- **Not a VM.** Debian runs under `proot` on Android's own kernel, near native speed. No root.
- **Why an app:** Android lets only an app, not Termux's shell, open a screen on a chosen display or
  take the external keyboard. The app is tiny (plain Java, built on the phone itself with
  `app/build.sh`).
- **Why Termux opens at boot:** the Play Store build of Termux cannot be told by other apps to run a
  command, so the app opens Termux once; its `~/.bashrc` starts `dockstationd`.
- **GPU:** optional, without root: `debian/gpu-turnip.sh` builds Mesa's Turnip (Vulkan for Adreno)
  for Android's own GPU interface, plus Zink (OpenGL on Vulkan). `turnip <app>` runs a program on
  the GPU; Brave uses it automatically (YouTube full screen 9 → 45 frames/s; menu entry "(no GPU)"
  as fallback). The older VirGL route stays available per app (`gpu <app>`). See
  `docs/benchmarks.md`.

## What Android needed changing (all reversible: `android/settings.sh revert`)

| Setting | Why |
|---|---|
| Stay awake while charging | The phone sleeping turned the monitor black. |
| Desktop mode on external displays | The monitor is its own screen, not a mirror. |
| Floating (freeform) windows **off** | Their invisible caption bar shrank the Linux view to a small window. |
| Child process restrictions off (phantom process killer) | Android killed Termux's processes beyond 32. |
| Suspend execution for cached apps **off** (app freezer) | ZTE's freezer froze Termux — desktop, sshd and all — despite its foreground service. |
| Battery "Unrestricted" for Termux, Termux:X11, Dockstation | Background work. |
| Accessibility: Termux:X11 KeyInterceptor, Dockstation input | System shortcuts go to Linux; keyboard forwarding while you use the phone; mouse kept on Linux. |
| Hidden API policy (`hidden_api_policy=1`) | Lets the app watch the mouse; Android sometimes puts it on the phone after re-plugging, and the app then drives Linux's pointer itself. |

## Status

| Step | State |
|---|---|
| Debian 13 + XFCE desktop (isolated container), audio, Brave | done |
| Auto start when the monitor is plugged in; start after boot | done (reboot test pending) |
| Switch Linux ⇄ Android (dock button, Ctrl+Alt+A, Dockstation icon) | done |
| Phone usable while docked; keyboard/mouse stay on Linux | done |
| Android interference: edge bars, keyboard toolbar, system shortcuts, caption bar | done |
| Wireless display (Miracast) detection | done (untested) |
| Cast to TV (Chromecast, no TV app, sound) | done (one Chromecast tested) |
| Updates from the phone (Touchpad screen; scripts, Linux setup, Cast sender, app) | done |
| GPU acceleration: Turnip/Zink (Brave by default), VirGL per app | done (Turnip optional, ~30 min build) |
| Scaling/theme, keyboard layout, phone storage in Linux, more apps | planned |

## Layout

| Path | Runs on | Purpose |
|---|---|---|
| `app/` | Phone | Dockstation app source (plain Java, `app/build.sh` builds it in Termux); APKs under Releases |
| `tv/` | TV | Dockstation Screen: shows the TV stream, sends the TV's keyboard and mouse (built by `app/build.sh ../tv dockstation-tv`) |
| `termux/stream.py` | Phone (Termux) | TV stream relay: starts the virtual screen (scrcpy server via the phone's own Wireless debugging), passes video, sound and input |
| `termux/dockstationd.sh` | Phone (Termux) | Monitor detection, desktop start, sshd, switch requests |
| `termux/request.py` | Phone (Termux) | Requests from the app (start Linux on the phone, Cast to TV), passed to dockstationd |
| `termux/cast.sh`, `termux/cast.py` | Phone (Termux) | Cast to TV: find Chromecasts (mDNS), start/stop the sender, the "TV" sound output |
| `termux/update.py` | Phone (Termux) | Updates from GitHub releases: daily check (the Touchpad screen's update bar), install, rollback |
| `debian/cast/` | Computer (Docker) → Debian | Cast sender: Open Screen pinned + `openscreen-live.patch` (live screen and sound), cross-built for arm64 |
| `termux/desktop.sh` | Phone (Termux) | `start` / `stop` / `status` of X, audio, VirGL, input receiver and XFCE |
| `termux/x11.sh`, `termux/x11-prefs.sh` | Phone (Termux) | X server; Termux:X11 preferences |
| `termux/install-desktop.sh` | Phone (Termux) | Install the Debian container and provision it |
| `termux/in-session.sh` | Phone (Termux) | Run a command inside the live XFCE session |
| `termux/in-debian.sh` | Phone (Termux) | Run a command in Debian as the desktop user (for always-on services) |
| `termux/bashrc-snippet.sh` | Phone (Termux) | Appended to `~/.bashrc`: starts dockstationd |
| `debian/provision.sh` | Debian | Packages, XFCE, locale, user, proot fixes (D-Bus, OpenGL), `gpu` |
| `debian/gpu-turnip.sh` | Debian | Optional: Mesa with Turnip for KGSL + Zink in `/opt/mesa-kgsl`, `turnip` command |
| `debian/dockstation-linux.sh` | Debian | `dockstation` command, Android dock button, Ctrl+Alt+A, `dockstation-input` |
| `debian/apps/brave.sh` | Debian | Brave with the flags proot needs |
| `android/*.sh` | Computer | Setup over adb (USB or Wi-Fi): connect, Termux SSH bootstrap, Termux:X11 and app install, Android settings (apply/revert), TV stream setup (`install-tv.sh`), SSH/push helpers, publishing a release (`release.sh`) |
| `AGENTS.md` | — | Installation instructions for AI coding agents (and humans) |
| `docs/` | — | Device facts, decisions, setup log, benchmarks |

## Setting up a phone

**With an AI coding agent** (Claude Code or similar): open this repo on a computer with `adb`,
connect the phone, and ask the agent to *"install Dockstation on my phone"*. It follows
[`AGENTS.md`](AGENTS.md): step-by-step commands with checks, what it must ask you first, and known
problems.

**By hand**: the same steps are in [`AGENTS.md`](AGENTS.md) — connect the phone
(`android/connect.sh`), SSH into Termux (`android/bootstrap-termux.sh`), copy the scripts
(`android/termux.sh push`), install Termux:X11 (`android/install-termux-x11.sh`), install the
desktop (`install-desktop.sh <user>` in Termux), install the app (`android/install-app.sh`
downloads the latest release; `--build` builds it from source), enable the start-up hook. `docs/setup-log.md` explains why each piece
exists.

## Troubleshooting

- App state (this phone hides app logs):
  `adb shell am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND --es cmd status`
- Termux side: `~/dockstation/desktop.sh status`, `~/dockstation/dockstationd.sh status`,
  logs in `~/.dockstation/`.

## Undo

- `android/settings.sh revert` restores the Android settings found before this project.
- Uninstall the Dockstation app and Termux:X11; remove `~/dockstation`, `~/.dockstation` and the
  dockstation block in `~/.bashrc` in Termux; `proot-distro remove debian`.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md) — free to use, change and share for any
**non-commercial** purpose (personal use, study, research, hobby projects, non-profits). Keep the
credit line below with any copy or changed version. Provided as is, without warranty or liability.
For commercial use, please ask.

> Required Notice: Copyright 2026 Muaid Mughrabi (https://github.com/muaid-mughrabi/dockstation)

Dockstation builds on [Termux](https://termux.dev), [Termux:X11](https://github.com/termux/termux-x11),
Debian and XFCE, each under its own license.
