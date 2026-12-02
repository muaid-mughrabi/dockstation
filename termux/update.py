#!/data/data/com.termux/files/usr/bin/python3
"""Updates Dockstation from its GitHub releases. Runs inside Termux.

  update.py check      is there a newer release? Tells the app, which shows an "Update Dockstation
                       to <version>" bar at the top of its Touchpad screen while there is one
                       (nothing else is shown). dockstationd runs it about once a day. Exit 0 if so.
  update.py apply      install the newest release (that bar; dockstationd runs it detached)
  update.py rollback   go back to the scripts before the last update (~/dockstation.old)

A release has three files, each checked against the SHA-256 GitHub lists for it:
  dockstation-<version>.tar.gz   ~/dockstation: the Termux scripts and the Linux setup
  dockstation-cast-sender        Cast to TV's sender in Debian (only if Cast to TV is installed)
  dockstation-<version>.apk      the app; the app downloads it itself and Android asks "Update?"

"apply" swaps ~/dockstation for the new one (the old one stays as ~/dockstation.old), restarts
dockstationd without touching the desktop, a cast or the monitor, and puts the old scripts back if
the new dockstationd does not come up. The Linux setup (install-desktop.sh) runs again only if it
changed. Log: ~/.dockstation/update.log. No updates are checked with ~/.dockstation/no-update-check.
"""
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
import urllib.request

REPO = "muaid-mughrabi/dockstation"
API = f"https://api.github.com/repos/{REPO}/releases/latest"
DOWNLOADS = f"https://github.com/{REPO}/releases/download/"
HOME = os.path.expanduser("~")
DIR = os.path.join(HOME, "dockstation")
OLD = DIR + ".old"
STATE = os.path.join(HOME, ".dockstation")
TMP = os.path.join(STATE, "update-tmp")
AVAILABLE = os.path.join(STATE, "update-available")   # the newer version, while there is one
CHECKED = os.path.join(STATE, "update-checked")       # touched after each successful check
LOG = os.path.join(STATE, "update.log")
PREFIX = os.environ.get("PREFIX", "/data/data/com.termux/files/usr")
SENDER = "/usr/local/bin/dockstation-cast-sender"
# The Linux setup: install-desktop.sh runs again when one of these changed.
SETUP = ("install-desktop.sh", "debian-provision.sh", "debian-dockstation-linux.sh")


def log(text):
    line = time.strftime("%F %T ") + text
    if sys.stdout.isatty():   # run by hand; from dockstationd stdout is the log itself
        print(line, flush=True)
    with open(LOG, "a") as f:
        f.write(line + "\n")


def version_tuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or ""))


def installed_version():
    try:
        with open(os.path.join(DIR, "VERSION")) as f:
            return f.read().strip()
    except OSError:
        return ""


def rootfs():
    base = os.path.join(PREFIX, "var/lib/proot-distro")
    for d in ("containers/debian/rootfs", "installed-rootfs/debian"):
        if os.path.isdir(os.path.join(base, d)):
            return os.path.join(base, d)
    return None


def latest():
    """The newest release with a bundle: {"version", "bundle", "apk", "sender"}; assets are
    (url, sha256). Releases from before the updater have no bundle: None."""
    req = urllib.request.Request(API, headers={"Accept": "application/vnd.github+json",
                                               "User-Agent": "dockstation-update"})
    with urllib.request.urlopen(req, timeout=30) as r:
        rel = json.load(r)
    found = {}
    for a in rel.get("assets", []):
        digest = (a.get("digest") or "").removeprefix("sha256:")
        url = a.get("browser_download_url", "")
        if not url.startswith(DOWNLOADS) or not re.fullmatch(r"[0-9a-f]{64}", digest):
            continue   # GitHub lists a digest for every upload; without one it is not used
        name = a["name"]
        if m := re.fullmatch(r"dockstation-(\d+(?:\.\d+)*)\.tar\.gz", name):
            found["version"], found["bundle"] = m.group(1), (url, digest)
        elif re.fullmatch(r"dockstation-\d+(?:\.\d+)*\.apk", name):
            found["apk"] = (url, digest)
        elif name == "dockstation-cast-sender":
            found["sender"] = (url, digest)
    return found if "bundle" in found else None


def download(asset, path):
    url, digest = asset
    h = hashlib.sha256()
    req = urllib.request.Request(url, headers={"User-Agent": "dockstation-update"})
    with urllib.request.urlopen(req, timeout=60) as r, open(path, "wb") as f:
        while chunk := r.read(1 << 16):
            h.update(chunk)
            f.write(chunk)
    if h.hexdigest() != digest:
        raise RuntimeError(f"checksum mismatch for {url}")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 16):
            h.update(chunk)
    return h.hexdigest()


def same_file(a, b):
    try:
        with open(a, "rb") as fa, open(b, "rb") as fb:
            return fa.read() == fb.read()
    except OSError:
        return False


def tell_app(cmd, **extras):
    """A command to the app's CommandReceiver, with the input token (as dockstationd's app())."""
    try:
        token = subprocess.run([os.path.join(DIR, "desktop.sh"), "token"], capture_output=True,
                               text=True, timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        token = ""
    args = ["am", "broadcast", "-n", "app.dockstation/.CommandReceiver",
            "-a", "app.dockstation.COMMAND", "--es", "cmd", cmd]
    for key, value in extras.items():
        args += ["--es", key, str(value)]
    if token:
        args += ["--es", "token", token]
    subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)


def check():
    rel = latest()
    now = installed_version()
    newer = rel is not None and version_tuple(rel["version"]) > version_tuple(now)
    with open(CHECKED, "w"):
        pass
    if newer:
        with open(AVAILABLE, "w") as f:
            f.write(rel["version"] + "\n")
        print(f"update available: {now or 'unknown'} -> {rel['version']}")
    else:
        if os.path.exists(AVAILABLE):
            os.remove(AVAILABLE)
        print(f"up to date ({now or 'unknown'})")
    tell_app("update", version=rel["version"] if newer else "")
    return newer


def dockstationd_up():
    """The new dockstationd and its request listener (the app's way in) both run."""
    def alive(pidfile):
        try:
            with open(os.path.join(STATE, pidfile)) as f:
                os.kill(int(f.read().strip()), 0)
            return True
        except (OSError, ValueError):
            return False
    for _ in range(20):
        time.sleep(1)
        if alive("dockstationd.pid") and alive("request.pid"):
            return True
    return False


def restart_dockstationd():
    subprocess.run([os.path.join(DIR, "dockstationd.sh"), "restart"], stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, timeout=60)
    return dockstationd_up()


def swap(new):
    """~/dockstation -> ~/dockstation.old, new -> ~/dockstation."""
    shutil.rmtree(OLD, ignore_errors=True)
    os.rename(DIR, OLD)
    try:
        os.rename(new, DIR)
    except OSError:
        os.rename(OLD, DIR)
        raise


def install_sender(path):
    root = rootfs()
    target = root + SENDER
    os.chmod(path, 0o755)
    shutil.move(path, target + ".new")
    os.replace(target + ".new", target)   # a running cast keeps the old file until it stops
    with open(os.path.join(DIR, "cast-libs.txt")) as f:
        libs = f.read().split()
    apt = ["proot-distro", "login", "--isolated", "--no-sysvipc", "debian", "--", "env",
           "DEBIAN_FRONTEND=noninteractive", "apt-get"]
    run = lambda *a: subprocess.run(apt + list(a), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.DEVNULL, timeout=1800).returncode == 0
    if not run("install", "-y", "-qq", "--no-install-recommends", *libs):
        # A library new to this release, unknown to an old package list.
        if not (run("update", "-qq") and run("install", "-y", "-qq", "--no-install-recommends", *libs)):
            raise RuntimeError("the cast sender's libraries could not be installed")


def apply():
    lock = open(os.path.join(STATE, "update.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("already updating")
        return 1
    now = installed_version()
    rel = latest()
    if rel is None or version_tuple(rel["version"]) <= version_tuple(now):
        log(f"up to date ({now})")
        tell_app("update", version="")
        tell_app("message", text=f"Dockstation is up to date ({now})")
        return 0
    version = rel["version"]
    log(f"updating {now or 'unknown'} -> {version}")
    shutil.rmtree(TMP, ignore_errors=True)
    os.makedirs(TMP)

    # Everything downloaded and checked before anything changes.
    bundle = os.path.join(TMP, "bundle.tar.gz")
    download(rel["bundle"], bundle)
    with tarfile.open(bundle) as t:
        if any(not (m.name == "dockstation" or m.name.startswith("dockstation/")) for m in t.getmembers()):
            raise RuntimeError("unexpected files in the bundle")
        t.extractall(os.path.join(TMP, "new"), filter="data")
    new = os.path.join(TMP, "new", "dockstation")
    with open(os.path.join(new, "VERSION")) as f:
        if f.read().strip() != version or not os.path.isfile(os.path.join(new, "dockstationd.sh")):
            raise RuntimeError("the bundle does not match its release")
    for name in os.listdir(new):   # tar's "data" filter may drop the execute bits
        if name.endswith((".sh", ".py")):
            os.chmod(os.path.join(new, name), 0o755)
    setup_changed = any(not same_file(os.path.join(DIR, n), os.path.join(new, n)) for n in SETUP)

    sender = None
    root = rootfs()
    if "sender" in rel and root and os.path.isfile(root + SENDER):   # Cast to TV is installed
        if sha256(root + SENDER) != rel["sender"][1]:
            sender = os.path.join(TMP, "sender")
            download(rel["sender"], sender)

    swap(new)
    log("scripts installed; restarting dockstationd")
    if not restart_dockstationd():
        log("the new dockstationd did not start: back to the old scripts")
        swap_back()
        tell_app("message", text=f"Update to {version} failed; still {now}")
        return 1

    problems = []
    if sender:
        log("installing the new cast sender")
        try:
            install_sender(sender)
        except (OSError, RuntimeError, subprocess.SubprocessError) as e:
            log(f"cast sender: {e}")
            problems.append("Cast to TV")
    if setup_changed:
        log("the Linux setup changed: install-desktop.sh (several minutes)")
        try:
            with open(os.path.join(STATE, "linux-user")) as f:
                user = f.read().strip()
            with open(LOG, "a") as out:
                ok = subprocess.run([os.path.join(DIR, "install-desktop.sh"), user], stdin=subprocess.DEVNULL,
                                    stdout=out, stderr=out, timeout=7200).returncode == 0
        except (OSError, subprocess.SubprocessError) as e:
            log(f"install-desktop.sh: {e}")
            ok = False
        if not ok:
            problems.append("the Linux setup")

    if os.path.exists(AVAILABLE):
        os.remove(AVAILABLE)
    tell_app("update", version="")
    if problems:
        text = f"Updated to {version}, but {' and '.join(problems)} failed (~/.dockstation/update.log)"
    else:
        text = f"Dockstation updated to {version}"
    log(text)
    tell_app("message", text=text)
    if "apk" in rel:   # the app compares versions itself; Android then asks to confirm
        tell_app("install", url=rel["apk"][0], sha256=rel["apk"][1], version=version)
    shutil.rmtree(TMP, ignore_errors=True)
    return 1 if problems else 0


def swap_back():
    broken = DIR + ".failed"
    shutil.rmtree(broken, ignore_errors=True)
    os.rename(DIR, broken)
    os.rename(OLD, DIR)
    shutil.rmtree(broken, ignore_errors=True)
    restart_dockstationd()


def rollback():
    if not os.path.isdir(OLD):
        print("nothing to roll back to (~/dockstation.old)")
        return 1
    now = installed_version()
    swap_back()
    log(f"rolled back from {now} to {installed_version()}")
    return 0


def main():
    os.makedirs(STATE, exist_ok=True)
    cmd = sys.argv[1] if len(sys.argv) == 2 else ""
    try:
        if cmd == "check":
            return 0 if check() else 1
        if cmd == "apply":
            return apply()
        if cmd == "rollback":
            return rollback()
    except Exception as e:   # a log line and a message on the phone, not a traceback nobody sees
        log(f"{cmd} failed: {e}")
        if cmd == "apply":
            tell_app("message", text="Update failed (~/.dockstation/update.log)")
        return 2
    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
