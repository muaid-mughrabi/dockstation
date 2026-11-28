# Tested device

The phone and monitor this project was built and tested on. Other Android 14+ phones with
USB-C video output should work the same way; details may differ by manufacturer.

Recorded 2026-11-28.

## Phone

| | |
|---|---|
| Model | RedMagic 8 Pro (`NX729J`) |
| SoC / GPU | Snapdragon 8 Gen 2 / Adreno 740 |
| OS | RedMagic OS 10.0.9 (Android 15, SDK 35) |
| RAM | 16 GB |
| Root | No |
| Termux | Google Play build `googleplay.2026.10.09` |

## Monitor

| | |
|---|---|
| Model | Lenovo P27h-30 (27") |
| Mode | 2560x1440 @ 75 Hz over USB-C (DisplayPort alt mode) |
| Power | Charges the phone over the same cable (reports "AC powered") |
| Android display | External display id `2` at connection time (can change; scripts look it up) |

## Android settings before this project (baseline)

| Setting | Value |
|---|---|
| `global force_desktop_mode_on_external_displays` | 1 |
| `global enable_freeform_support` | 1 |
| `global force_resizable_activities` | 0 |
| `global enable_non_resizable_multi_window` | 0 |
| `global stay_on_while_plugged_in` | 0 (user later set it to 15 in Developer options) |
| `system screen_off_timeout` | 15000 (15 s) |
| External display density | 213 |

## Stock desktop mode

With desktop mode on, the monitor shows ZTE's `SecondaryDisplayLauncher`: a wallpaper
upscaled from phone resolution and a single app-drawer button — no taskbar, clock,
notifications or app switching. See `screenshots/01-stock-secondary-launcher.png`.

When the phone screen times out and locks, the whole external display goes black.
