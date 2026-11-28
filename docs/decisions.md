# Decisions

## Linux desktop in Termux instead of Android desktop mode (2026-11-28)

Options considered:

1. **Android desktop mode + a launcher (Taskbar)** — Android apps in floating windows.
   Rejected as the main desktop: many apps are phone-shaped, no real desktop software,
   and the phone maker's desktop mode support is minimal.
2. **Linux desktop in Termux (proot + Termux:X11)** — chosen. Real desktop apps and a real
   window manager (snapping, Alt+Tab, workspaces). Near-native speed, no root.
3. **A real VM** — rejected. Android's VM framework (AVF) is effectively Pixel-only; QEMU
   without KVM is far too slow. Windows x86 apps, if ever needed, go through Winlator.

Android's desktop mode setting stays on only so the monitor is a separate screen.

## Debian as the Linux distribution (2026-11-28)

- Broad arm64 package coverage; VS Code ships an official arm64 `.deb`.
- Works without systemd (proot cannot run it).
- Ubuntu rejected: Firefox/Chromium are snap-only, and snaps need systemd.
- Arch rejected: rolling releases break more often. Alpine rejected: musl breaks prebuilt apps.
- Downside: older app versions on stable (e.g. Firefox ESR).

## XFCE as the desktop (2026-11-28)

Light, works well under proot, and fully customisable (panels, menus, docks, themes,
snapping, shortcuts). Other desktops (KDE Plasma, MATE, LXQt, i3) can be installed side by
side later. GNOME is avoided because it needs systemd.

## Keep the Play Store Termux (2026-11-28)

Verified that the Play build can run the Termux:X11 server and draw on the monitor, so there
is no need to switch to the GitHub/F-Droid build (which would wipe existing Termux data).
Use the non-`sharedUid` Termux:X11 APK, since the shared-UID variant needs matching signatures.

## Drive Termux over SSH (2026-11-28)

adb cannot run commands as the Termux user, so Termux runs `sshd` (port 8022) and the Mac
connects with a dedicated key (`~/.ssh/dockstation_ed25519`). Setup commands live as
scripts in `termux/` and are copied over with `android/termux.sh push`.

## TV: own stream instead of Miracast (2026-11-28)

Miracast lets the receiver choose the resolution (the tested TV chose 640×480, max 720p) and its
lag is high. Google Cast can only mirror. A VNC server would be sharp but encodes on the CPU
(choppy video, battery). Moonlight/Sunshine cannot inject input without root (no uinput in proot).
Chosen: a virtual display of the TV's size created by the scrcpy server as shell (via the phone's
own Wireless debugging), hardware H.264, raw PCM audio, and a small TV app; input goes straight to
Linux (XTest). Costs: Wireless debugging must be on; the TV needs our app (sideloaded with adb).
