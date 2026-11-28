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
