#!/data/data/com.termux/files/usr/bin/python3
"""Requests from the Dockstation app to dockstationd, on 127.0.0.1:47813. Runs inside Termux.

The app cannot run commands in Termux (the Play Store build has no RUN_COMMAND), but it may
connect to a local port. One line per connection: "<token> <command> [arguments]". The token is
the input token dockstationd hands the app (~/.dockstation/input.token); allowed commands are passed
to dockstationd's FIFO. Replies "ok" or "no" ("cast": "ok start" or "ok stop", for the app's message).

  linux             show the Linux desktop; on the phone screen it is started first if it was stopped
  reveal            make Termux:X11 show its pointer on the monitor (dockstationd's reveal_pointer)
  cast              start or stop casting Linux to a Chromecast (cast.sh; starts with the first found)
  cast <ip> [name]  cast to that Chromecast (the app's TV picker)
  casts             for the picker, answered here: "casting <ip> <name>" while casting, else the
                    Chromecasts on the Wi-Fi ("found", then "<ip> <name>" lines; cast.py) or "none"
  update            install the newest Dockstation release (update.py apply)
"""
import hmac
import os
import re
import socketserver
import subprocess

STATE = os.path.expanduser("~/.dockstation")
FIFO = os.path.join(os.environ.get("PREFIX", "/data/data/com.termux/files/usr"), "tmp/dockstation.cmd")
PORT = 47813
ALLOWED = {"linux", "reveal", "cast", "update"}
HERE = os.path.dirname(os.path.abspath(__file__))
IP = re.compile(r"\d{1,3}(\.\d{1,3}){3}")


def token():
    try:
        with open(os.path.join(STATE, "input.token")) as f:
            return f.read().strip()
    except OSError:
        return ""


def casting():
    try:
        with open(os.path.join(STATE, "cast.pid")) as f:
            os.kill(int(f.read().strip()), 0)
        return True
    except (OSError, ValueError):
        return False


def casts():
    """The picker's list: what is being cast to, or the Chromecasts on the Wi-Fi."""
    if casting():
        try:
            with open(os.path.join(STATE, "cast-target")) as f:
                return "casting " + f.read().strip()
        except OSError:
            return "casting"
    try:
        found = subprocess.run(["python3", os.path.join(HERE, "cast.py"), "find"], capture_output=True,
                               text=True, timeout=15).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        found = ""
    return "found\n" + found if found else "none"


def cast_arguments(args):
    """"<ip> [name]" from the picker, made safe for dockstationd's line; None if not an address."""
    parts = args.split(None, 1)
    if not parts or not IP.fullmatch(parts[0]):
        return None
    name = re.sub(r"[^\w .()'&+-]", "", parts[1] if len(parts) > 1 else "")[:60].strip()
    return (parts[0] + " " + name).strip()


def to_dockstationd(command):
    try:   # dockstationd keeps the FIFO open, so this never blocks; without it: ENXIO
        fd = os.open(FIFO, os.O_WRONLY | os.O_NONBLOCK)
    except OSError:
        return False
    try:
        os.write(fd, (command + "\n").encode())
        return True
    finally:
        os.close(fd)


class Handler(socketserver.StreamRequestHandler):
    timeout = 5

    def handle(self):
        try:
            line = self.rfile.readline(300).decode("utf-8", "replace").strip()
        except OSError:
            return
        words = line.split(None, 2)
        known = token()
        command, args = (words[1], words[2] if len(words) > 2 else "") if len(words) >= 2 else ("", "")
        ok = (known != "" and len(words) >= 2 and hmac.compare_digest(known, words[0])
              and (command in ALLOWED or command == "casts")
              and (args == "" or command == "cast"))
        reply = "no"
        if ok and command == "casts":
            reply = casts()
        elif ok and command == "cast" and args:
            target = cast_arguments(args)
            if target and to_dockstationd("cast " + target):
                reply = "ok start"
        elif ok:
            detail = ("stop" if casting() else "start") if command == "cast" else ""
            if to_dockstationd(command):
                reply = ("ok " + detail).strip()
        try:
            self.wfile.write(reply.encode() + b"\n")
        except OSError:
            pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server(("127.0.0.1", PORT), Handler) as server:
        server.serve_forever()
