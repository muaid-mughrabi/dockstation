# Dockstation

Turn a RedMagic 8 Pro (no root) into a pocket PC: plug it into a monitor over USB-C and get a
real desktop with overlapping, resizable windows — similar to Samsung DeX, but built from a
Linux desktop running inside Termux, with Android one key press away.

## Daily use

| You want to… | Do this |
|---|---|
| Use the desktop | Plug the phone into the monitor. The Linux desktop starts and appears full screen (a few seconds). |
| Switch to Android on the monitor | Click the **Android** (phone) button at the end of the dock, or press **Ctrl+Alt+A**. Linux keeps running. |
| Switch back to Linux | On Android's monitor desktop, open the app drawer (round button) → **Linux Desktop**. |
| Keyboard/mouse went to the phone (you touched the phone) | Swipe down on the phone → tap the **Desktop** tile (or the **Linux Desktop** icon), then click once on the monitor. Android gives input to one screen at a time; touching the phone takes it. |
| Stop using the monitor | Unplug. Linux keeps running (apps stay open, like DeX); the phone returns to its home screen and the wake lock is released. |
| After a phone reboot | Nothing: the Dockstation app opens Termux once at boot, which starts everything. |

## How it works

```
 Monitor (USB-C, 2560x1440)
 ├─ Termux:X11 app, full screen  ← shows the Linux desktop
 │   └─ X server :0 (termux-x11) ← runs in Termux
 │       └─ Debian 13 (proot-distro, isolated) + XFCE + Brave
 └─ Android's own monitor desktop (when switched to Android)

 Termux:   dockstationd ── watches for the monitor (cmd display), starts the desktop, keeps sshd up,
                      │    takes "switch" requests from Linux via /tmp/dockstation.cmd (FIFO)
                      └─▶ am broadcast ─▶ Dockstation app (app/) ─▶ opens Linux or Android
                                                                   on the monitor
```

- **Not a VM.** Debian runs under `proot` on Android's own kernel, near native speed. No root.
- **Why an app:** Android lets only an app, not Termux's shell, open a screen on a chosen display.
  The app is tiny (plain Java, built on the phone itself with `app/build.sh`).
- **Why Termux opens at boot:** the Play Store build of Termux cannot be told by other apps to run a
  command, so the app opens Termux once; its `~/.bashrc` starts `dockstationd`.
- **GPU:** VirGL (Adreno 740) is available per app (`gpu <app>`); it helps 3D, not video — see
  `docs/benchmarks.md`.

## Status

| Step | State |
|---|---|
| Debian 13 + XFCE desktop (isolated container), audio, Brave | done |
| Auto start when the monitor is plugged in; start after boot | done (unplug/reboot test pending) |
| Switch Linux ⇄ Android (dock button, Ctrl+Alt+A, Linux Desktop icon) | done |
| Android interference: edge bars (mouse capture), keyboard toolbar hidden, system shortcuts go to Linux (KeyInterceptor), floating windows off (no caption bar shrinking the Linux view) | done |
| Phantom process killer disabled (Android kills Termux children otherwise) | done |
| GPU acceleration via VirGL, opt-in per app | done; helps 3D, not video |
| Scaling/theme, keyboard layout, phone storage in Linux, more apps | planned |

## Layout

| Path | Runs on | Purpose |
|---|---|---|
| `app/` | built on the phone | Dockstation app: opens Linux/Android on a display; boot start; Linux Desktop icon |
| `termux/dockstationd.sh` | Phone (Termux) | Monitor detection, desktop start, sshd, switch requests |
| `termux/desktop.sh` | Phone (Termux) | `start` / `stop` / `status` of X, audio, VirGL and XFCE |
| `termux/x11.sh`, `termux/x11-prefs.sh` | Phone (Termux) | X server; Termux:X11 preferences |
| `termux/install-desktop.sh` | Phone (Termux) | Install the Debian container and provision it |
| `termux/in-session.sh` | Phone (Termux) | Run a command inside the live XFCE session |
| `termux/bashrc-snippet.sh` | Phone (Termux) | Appended to `~/.bashrc`: starts dockstationd |
| `debian/provision.sh` | Debian | Packages, XFCE, locale, user, proot fixes (D-Bus, OpenGL), `gpu` |
| `debian/dockstation-linux.sh` | Debian | `dockstation` command, Android dock button, Ctrl+Alt+A |
| `debian/apps/brave.sh` | Debian | Brave with the flags proot needs |
| `android/*.sh` | Mac | adb discovery, Android settings (apply/revert), SSH/push helpers |
| `docs/` | — | Device facts, decisions, setup log, benchmarks |

## Setting up a phone

See `docs/setup-log.md` for every step; in short: Termux + Termux:X11, `android/settings.sh apply`,
`termux/install-desktop.sh`, build and install the app (`app/build.sh`), grant it "display over
other apps", append `termux/bashrc-snippet.sh` to Termux's `~/.bashrc`.

## Undo

- `android/settings.sh revert` restores the Android settings found before this project.
- Uninstall the Dockstation app and Termux:X11; remove `~/dockstation`, `~/.dockstation` and the
  dockstation block in `~/.bashrc` in Termux; `proot-distro remove debian`.
