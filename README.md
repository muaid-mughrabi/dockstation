# Dockstation

Turn a RedMagic 8 Pro (no root) into a pocket PC: plug it into a monitor over USB-C and get a
real Linux desktop with overlapping, resizable windows — similar to Samsung DeX — while the phone
itself stays a normal phone.

- **Linux on the monitor**: Debian 13 + XFCE + Brave, running inside Termux (no root, no VM).
- **Phone stays usable**: touch and the on-screen keyboard keep working on the phone, while the
  external keyboard and mouse keep controlling the Linux desktop.
- **Android one click away**: switch the monitor to Android's own desktop and back.
- **Plug and play**: plugging in the monitor starts everything; works after a reboot without a
  computer.

## Daily use

| You want to… | Do this |
|---|---|
| Use the desktop | Plug the phone into the monitor. The Linux desktop starts and appears full screen (a few seconds). |
| Use the phone at the same time | Just use it. Touch and the on-screen keyboard work on the phone; the external keyboard and mouse keep controlling Linux on the monitor. |
| Use the keyboard/mouse for the phone instead | Swipe down on the phone → switch off the **Monitor input** quick-settings tile. Switch it on again to return to normal. |
| Switch the monitor to Android | Click the **Android** (phone) button at the end of the dock, or press **Ctrl+Alt+A**. Linux keeps running. Android apps open full screen there. |
| Switch back to Linux | On Android's monitor desktop, open the app drawer (round button) → **Linux Desktop**. |
| Stop using the monitor | Unplug. Linux keeps running (apps stay open, like DeX); the phone returns to its home screen. |
| After a phone reboot | Nothing: the Dockstation app opens Termux once at boot, which starts everything. |

## Wireless (casting) instead of USB-C

Android on this phone supports **Miracast** wireless displays, which Android treats as a second
screen like the USB-C monitor; Dockstation detects them too (`type WIFI`). Start it from Android's
**Cast / Wireless display** settings with a Miracast receiver: most smart TVs, a Windows PC
("Wireless Display" app), or a Miracast dongle. Expect some lag (video is compressed over Wi-Fi):
fine for documents and browsing, not for fast typing or games. **Chromecast / Google Cast is not
Miracast**: it only mirrors the phone screen and cannot be a separate desktop.
*(Not yet tested with a receiver.)*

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
                     └─▶ am broadcast ─▶ Dockstation app (app/)
                                          ├─ opens Linux or Android on the monitor
                                          ├─ opens Termux at boot (starts dockstationd)
                                          └─ InputRouterService: while the phone has focus and
                                             Linux is on the monitor, sends the external keyboard
                                             and mouse to dockstation-input
```

- **Not a VM.** Debian runs under `proot` on Android's own kernel, near native speed. No root.
- **Why an app:** Android lets only an app, not Termux's shell, open a screen on a chosen display or
  take the external keyboard and mouse. The app is tiny (plain Java, built on the phone itself with
  `app/build.sh`).
- **Why Termux opens at boot:** the Play Store build of Termux cannot be told by other apps to run a
  command, so the app opens Termux once; its `~/.bashrc` starts `dockstationd`.
- **GPU:** VirGL (Adreno 740) is available per app (`gpu <app>`); it helps 3D, not video — see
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
| Accessibility: Termux:X11 KeyInterceptor, Dockstation input | System shortcuts go to Linux; keyboard/mouse forwarding. |

## Status

| Step | State |
|---|---|
| Debian 13 + XFCE desktop (isolated container), audio, Brave | done |
| Auto start when the monitor is plugged in; start after boot | done (reboot test pending) |
| Switch Linux ⇄ Android (dock button, Ctrl+Alt+A, Linux Desktop icon) | done |
| Phone usable while docked; keyboard/mouse stay on Linux | done (needs test with a physical keyboard/mouse) |
| Android interference: edge bars, keyboard toolbar, system shortcuts, caption bar | done |
| Wireless display (Miracast) detection | done (untested) |
| GPU acceleration via VirGL, opt-in per app | done; helps 3D, not video |
| Scaling/theme, keyboard layout, phone storage in Linux, more apps | planned |

## Layout

| Path | Runs on | Purpose |
|---|---|---|
| `app/` | built on the phone | Dockstation app: displays, boot start, input forwarding, quick-settings tile |
| `termux/dockstationd.sh` | Phone (Termux) | Monitor detection, desktop start, sshd, switch requests |
| `termux/desktop.sh` | Phone (Termux) | `start` / `stop` / `status` of X, audio, VirGL, input receiver and XFCE |
| `termux/x11.sh`, `termux/x11-prefs.sh` | Phone (Termux) | X server; Termux:X11 preferences |
| `termux/install-desktop.sh` | Phone (Termux) | Install the Debian container and provision it |
| `termux/in-session.sh` | Phone (Termux) | Run a command inside the live XFCE session |
| `termux/bashrc-snippet.sh` | Phone (Termux) | Appended to `~/.bashrc`: starts dockstationd |
| `debian/provision.sh` | Debian | Packages, XFCE, locale, user, proot fixes (D-Bus, OpenGL), `gpu` |
| `debian/dockstation-linux.sh` | Debian | `dockstation` command, Android dock button, Ctrl+Alt+A, `dockstation-input` |
| `debian/apps/brave.sh` | Debian | Brave with the flags proot needs |
| `android/*.sh` | Computer | adb discovery, Android settings (apply/revert), SSH/push helpers |
| `docs/` | — | Device facts, decisions, setup log, benchmarks |

## Setting up a phone

See `docs/setup-log.md` for every step; in short: Termux + Termux:X11, `android/settings.sh apply`,
`termux/install-desktop.sh`, build and install the app (`app/build.sh`), grant it "display over
other apps", append `termux/bashrc-snippet.sh` to Termux's `~/.bashrc`.

## Troubleshooting

- App state (this phone hides app logs):
  `adb shell am broadcast -n app.dockstation/.CommandReceiver -a app.dockstation.COMMAND --es cmd status`
- Termux side: `~/dockstation/desktop.sh status`, `~/dockstation/dockstationd.sh status`,
  logs in `~/.dockstation/`.

## Undo

- `android/settings.sh revert` restores the Android settings found before this project.
- Uninstall the Dockstation app and Termux:X11; remove `~/dockstation`, `~/.dockstation` and the
  dockstation block in `~/.bashrc` in Termux; `proot-distro remove debian`.
