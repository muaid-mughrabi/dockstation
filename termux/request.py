#!/data/data/com.termux/files/usr/bin/python3
"""Requests from the Dockstation app to dockstationd, on 127.0.0.1:47813. Runs inside Termux.

The app cannot run commands in Termux (the Play Store build has no RUN_COMMAND), but it may
connect to a local port. One line per connection: "<token> <command>". The token is the input
token dockstationd hands the app (~/.dockstation/input.token); allowed commands are passed to
dockstationd's FIFO. Replies "ok" or "no" ("cast": "ok start" or "ok stop", for the app's message).

  linux   show the Linux desktop; on the phone screen it is started first if it was stopped
  reveal  make Termux:X11 show its pointer on the monitor (dockstationd's reveal_pointer)
  cast    start or stop casting Linux to a Chromecast (cast.sh)
  update  install the newest Dockstation release (update.py apply)
"""
import hmac
import os
import socketserver

STATE = os.path.expanduser("~/.dockstation")
FIFO = os.path.join(os.environ.get("PREFIX", "/data/data/com.termux/files/usr"), "tmp/dockstation.cmd")
PORT = 47813
ALLOWED = {"linux", "reveal", "cast", "update"}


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
            words = self.rfile.readline(200).decode("ascii", "replace").split()
        except OSError:
            return
        known = token()
        ok = (len(words) == 2 and words[1] in ALLOWED and known != ""
              and hmac.compare_digest(known, words[0]))
        reply = "no"
        if ok:
            detail = ("stop" if casting() else "start") if words[1] == "cast" else ""
            if to_dockstationd(words[1]):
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
