#!/data/data/com.termux/files/usr/bin/python3
"""Requests from the Dockstation app to dockstationd, on 127.0.0.1:47813. Runs inside Termux.

The app cannot run commands in Termux (the Play Store build has no RUN_COMMAND), but it may
connect to a local port. One line per connection: "<token> <command>". The token is the input
token dockstationd hands the app (~/.dockstation/input.token); allowed commands are passed to
dockstationd's FIFO. Replies "ok" or "no".

  linux   show the Linux desktop; on the phone screen it is started first if it was stopped
  reveal  make Termux:X11 show its pointer on the monitor (dockstationd's reveal_pointer)
"""
import hmac
import os
import socketserver

STATE = os.path.expanduser("~/.dockstation")
FIFO = os.path.join(os.environ.get("PREFIX", "/data/data/com.termux/files/usr"), "tmp/dockstation.cmd")
PORT = 47813
ALLOWED = {"linux", "reveal"}


def token():
    try:
        with open(os.path.join(STATE, "input.token")) as f:
            return f.read().strip()
    except OSError:
        return ""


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
              and hmac.compare_digest(known, words[0]) and to_dockstationd(words[1]))
        try:
            self.wfile.write(b"ok\n" if ok else b"no\n")
        except OSError:
            pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server(("127.0.0.1", PORT), Handler) as server:
        server.serve_forever()
