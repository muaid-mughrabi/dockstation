# Pocket Desktop

Turn a RedMagic 8 Pro (no root) into a pocket PC: plug it into a monitor over USB-C and get a
real desktop with overlapping, resizable windows — similar to Samsung DeX, but built from a
Linux desktop running inside Termux.

## How it works

```
 Monitor (USB-C, 2560x1440)
 └─ Termux:X11 app, fullscreen on the external display     ← Android app that shows an X11 screen
    └─ X server :0 (termux-x11)                            ← runs in Termux
       └─ Debian (proot-distro) + XFCE desktop + apps      ← Linux userland, no root, no VM
```

- **Not a VM.** Debian runs under `proot` on Android's own kernel, so it is near-native speed.
- **No root needed.** Everything is installed as normal apps / Termux packages.
- Android's own desktop mode is only used to give the monitor its own screen instead of a mirror.

## Status

| Step | State |
|---|---|
| adb over Wi-Fi with automatic port discovery | done |
| Stay awake while charging (monitor no longer goes black) | done |
| Termux:X11 installed, fullscreen 2560x1440 on the monitor | done |
| X server works with the Google Play build of Termux | verified |
| Debian 13 + XFCE desktop (isolated container) | done |
| Audio (PulseAudio → Android → monitor over HDMI) | plays without errors |
| Brave browser (default browser, proot launch flags) | done |
| GPU acceleration via VirGL, opt-in per app (`gpu <app>`, "Brave (GPU)") | done; helps 3D, not video (see docs/benchmarks.md) |
| Phantom process killer disabled (Android kills Termux children otherwise) | done |
| More apps (VS Code, LibreOffice) | planned |
| One-tap start/stop from the phone | planned |

## Layout

| Path | Runs on | Purpose |
|---|---|---|
| `android/connect.sh` | Mac | Find the phone's wireless-debugging port via mDNS and `adb connect` |
| `android/settings.sh` | Mac | `status` / `apply` / `revert` the Android settings this project needs |
| `android/show-desktop.sh` | Mac | Show Termux:X11 fullscreen on the external monitor |
| `android/termux.sh` | Mac | SSH into Termux, or `push` the `termux/` scripts to the phone |
| `termux/x11.sh` | Phone | `start` / `stop` / `status` of the X server |
| `termux/x11-prefs.sh` | Phone | Termux:X11 preferences for monitor use |
| `termux/install-desktop.sh` | Phone | Install the Debian container and run `debian/provision.sh` in it |
| `termux/desktop.sh` | Phone | `start` / `stop` / `status` of the whole desktop (X, audio, XFCE) |
| `termux/in-session.sh` | Phone | Run a command inside the live XFCE session (e.g. `xfconf-query`) |
| `debian/apps/brave.sh` | Debian | Install Brave from its official repo with the flags proot needs |
| `debian/provision.sh` | Debian | Packages, XFCE, locale, user, and the proot fixes (D-Bus, OpenGL) |
| `docs/` | — | Device facts, decisions and a setup log |

## Requirements

- Phone paired with the Mac for wireless debugging (Developer options → Wireless debugging)
- Termux (the Play Store build works) with `sshd` running and the project key authorised
- Termux:X11 app (universal release APK from github.com/termux/termux-x11)

## Undo

- `android/settings.sh revert` restores the Android settings found before this project.
- Uninstall Termux:X11; remove `~/pocket-desktop` and `~/.pocket-desktop` in Termux.
