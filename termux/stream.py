#!/data/data/com.termux/files/usr/bin/python3
"""dockstation-stream: the Linux desktop on a TV over the home network, sharp at the TV's size.

Miracast lets the TV pick the resolution (this one picked 640x480). Instead, the TV runs the
"Dockstation Screen" app (tv/) and asks for the size it wants:

  1. Through Wireless debugging (the phone connecting to itself; Termux's adb is paired once),
     Android's shell user runs the scrcpy server (https://github.com/Genymobile/scrcpy,
     Apache-2.0, unmodified, checksum-pinned). It creates a virtual display of that size and
     streams it hardware-encoded (H.264), plus the phone's sound (raw PCM; the phone goes quiet).
  2. dockstationd sees that display (~/.dockstation/stream.display) and shows Linux on it, like
     on a monitor: the dock's Android button, media pause on disconnect etc. work the same.
  3. This relay passes the stream to the TV and the TV's keyboard and mouse to Linux
     (dockstation-input, XTest).

Network (home Wi-Fi):
  TCP 47820  stream. The TV must first send the key in ~/.dockstation/stream.key.
  UDP 47820  discovery: "dockstation?" -> "dockstation <phone model>".

TV -> phone: text lines. First "hello <key> <width> <height> <dpi>", then input events in the
dockstation-input format (m dx dy | a x y | b button 0/1 | k keycode 0/1 | c 0/1 pointer hidden),
"p <n>" (latency probe, answered with P), "s <text>" (TV statistics, logged).
Phone -> TV: first a line "ok" (or "no"), then messages [type u8][length u32][payload]:
  C  stream ('v'/'a') u8, scrcpy codec id u32      S  video size: width u32, height u32
  V  video packet: flags u8 (1 config, 2 key frame), pts u64, data
  A  audio packet: same layout (raw: 16-bit little-endian stereo PCM at 48 kHz)
  I  status text for the TV to show (UTF-8)
  P  answer to "p <n>": the same <n> (UTF-8)

  stream.py run     serve (started by dockstationd)
  stream.py key     print the key for the TV app
  stream.py check   can the phone reach its own Wireless debugging? (prints the adb serial)
"""
import hashlib
import hmac
import os
import re
import secrets
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.request

HOME = os.environ["HOME"]
PREFIX = os.environ.get("PREFIX", "/data/data/com.termux/files/usr")
STATE = os.path.join(HOME, ".dockstation")
PORT = 47820
INPUT_PORT = 47811
SCRCPY = "5.0.1"
SERVER_SHA256 = "764eb6f79811d5211fe9df341120882ba9994c7a61b897d7bf3fb662e53bc536"
SERVER_URL = f"https://github.com/Genymobile/scrcpy/releases/download/v{SCRCPY}/scrcpy-server-v{SCRCPY}"
SERVER_LOCAL = os.path.join(STATE, f"scrcpy-server-v{SCRCPY}")
SERVER_DEVICE = "/data/local/tmp/dockstation-scrcpy-server.jar"
KEY_FILE = os.path.join(STATE, "stream.key")
TOKEN_FILE = os.path.join(STATE, "input.token")
DISPLAY_FILE = os.path.join(STATE, "stream.display")
FIFO = os.path.join(PREFIX, "tmp", "dockstation.cmd")
VIDEO_BIT_RATE = 16_000_000
# Encoder: output each frame at once (KEY_LATENCY=1; and Qualcomm's own low-latency switch).
VIDEO_CODEC_OPTIONS = os.environ.get("DOCKSTATION_CODEC_OPTIONS",
                                     "latency=1,vendor.qti-ext-enc-low-latency.enable=1")
EVENT = re.compile(r"(m -?\d{1,4} -?\d{1,4}|a \d{1,5} \d{1,5}|b \d{1,2} [01]|k \d{1,3} [01]|c [01])")


class Problem(Exception):
    """Something the person has to fix; the text is shown on the TV."""


def log(*args):
    print(time.strftime("%F %T"), *args, flush=True)


def stream_key():
    if not os.path.exists(KEY_FILE):
        old = os.umask(0o077)
        try:
            with open(KEY_FILE, "w") as f:
                f.write(secrets.token_hex(16) + "\n")
        finally:
            os.umask(old)
    with open(KEY_FILE) as f:
        return f.read().strip()


def sh(*cmd, timeout=20):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)


def poke_dockstationd():
    """Make dockstationd look at the displays now instead of at its next poll."""
    try:
        fd = os.open(FIFO, os.O_WRONLY | os.O_NONBLOCK)
        os.write(fd, b"check\n")
        os.close(fd)
    except OSError:
        pass


# ---- adb to this phone (Wireless debugging) ----

def _mdns_name(b, o):
    labels, end = [], None
    while b[o]:
        if b[o] & 0xC0 == 0xC0:
            end = end or o + 2
            o = ((b[o] & 0x3F) << 8) | b[o + 1]
            continue
        labels.append(b[o + 1:o + 1 + b[o]].decode(errors="replace"))
        o += 1 + b[o]
    return ".".join(labels), (end or o + 1)


def adb_ports():
    """Ports of Wireless debugging services on the network (mDNS), this phone's first."""
    q = struct.pack(">6H", 0, 0, 1, 0, 0, 0)
    q += b"".join(bytes([len(p)]) + p.encode() for p in "_adb-tls-connect._tcp.local".split("."))
    q += b"\0" + struct.pack(">HH", 12, 1)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(0.3)
    found = []
    try:
        s.sendto(q, ("224.0.0.251", 5353))
        me = s.getsockname()[0]
        end = time.time() + 2
        while time.time() < end:
            try:
                b, addr = s.recvfrom(9000)
            except socket.timeout:
                continue
            counts = struct.unpack(">4H", b[4:12])
            o = 12
            for _ in range(counts[0]):
                o = _mdns_name(b, o)[1] + 4
            for _ in range(sum(counts[1:])):
                o = _mdns_name(b, o)[1]
                rtype, _, _, rlen = struct.unpack(">HHIH", b[o:o + 10])
                o += 10
                if rtype == 33:   # SRV: priority, weight, port, target
                    found.append((addr[0] != me, struct.unpack(">H", b[o + 4:o + 6])[0]))
                o += rlen
    except OSError as e:
        log("mDNS lookup failed:", e)
    finally:
        s.close()
    return [p for _, p in sorted(set(found))]


def adb_works(serial):
    try:
        return sh("adb", "-s", serial, "shell", "echo ok", timeout=8).stdout.strip() == "ok"
    except subprocess.TimeoutExpired:
        return False


def adb_target():
    for line in sh("adb", "devices").stdout.splitlines()[1:]:
        p = line.split()
        if p and p[0].startswith("127.0.0.1:"):
            if len(p) > 1 and p[1] == "device" and adb_works(p[0]):
                return p[0]
            sh("adb", "disconnect", p[0])   # stale port from an earlier Wireless debugging session
    for port in adb_ports():
        serial = f"127.0.0.1:{port}"
        out = sh("adb", "connect", serial).stdout
        if "connected" in out and adb_works(serial):
            log("adb connected to", serial)
            return serial
        sh("adb", "disconnect", serial)
    raise Problem("The phone's Wireless debugging is off. On the phone: Settings > Developer "
                  "options > Wireless debugging (on the same Wi-Fi as the TV).")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_server(serial):
    have = sh("adb", "-s", serial, "shell", f"sha256sum {SERVER_DEVICE} 2>/dev/null").stdout.split()
    if have[:1] == [SERVER_SHA256]:
        return
    if not (os.path.exists(SERVER_LOCAL) and sha256(SERVER_LOCAL) == SERVER_SHA256):
        log("downloading", SERVER_URL)
        tmp = SERVER_LOCAL + ".part"
        urllib.request.urlretrieve(SERVER_URL, tmp)
        if sha256(tmp) != SERVER_SHA256:
            os.remove(tmp)
            raise Problem("The downloaded stream server has the wrong checksum.")
        os.replace(tmp, SERVER_LOCAL)
    r = sh("adb", "-s", serial, "push", SERVER_LOCAL, SERVER_DEVICE, timeout=60)
    if r.returncode:
        raise Problem("Could not copy the stream server: " + (r.stderr or r.stdout).strip())


def stream_displays():
    out = sh("cmd", "display", "get-displays").stdout
    return set(re.findall(r'Display id (\d+): DisplayInfo\{"scrcpy"', out))


# ---- one TV ----

def recv_exact(sock, n):
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise EOFError
        buf += chunk
    return bytes(buf)


class Session:
    current = None
    lock = threading.RLock()   # close() may run while handle() holds it (takeover)

    def __init__(self, conn, addr):
        self.conn, self.addr = conn, addr
        self.send_lock = threading.Lock()
        self.closed = threading.Event()
        self.proc = self.serial = self.fport = self.input = None
        self.sockets = []

    def send(self, kind, payload=b""):
        with self.send_lock:
            self.conn.sendall(struct.pack(">cI", kind, len(payload)) + payload)

    def info(self, text):
        log(f"[{self.addr[0]}]", text)
        try:
            self.send(b"I", text.encode())
        except OSError:
            pass

    def handle(self):
        try:
            self.conn.settimeout(10)
            f = self.conn.makefile("rb")
            hello = f.readline(300).decode(errors="replace").split()
            if (len(hello) != 5 or hello[0] != "hello"
                    or not hmac.compare_digest(hello[1].encode(), stream_key().encode())):
                log(f"[{self.addr[0]}] refused: wrong key")
                self.conn.sendall(b"no\n")
                return
            w, h, dpi = (int(x) for x in hello[2:5])
            if not (320 <= w <= 3840 and 240 <= h <= 2160 and 72 <= dpi <= 640):
                self.conn.sendall(b"no\n")
                return
            self.conn.sendall(b"ok\n")
            self.conn.settimeout(None)
            with Session.lock:
                if Session.current:
                    Session.current.close()   # a TV that reconnects takes over
                Session.current = self
            self.start(w - w % 8, h - h % 8, dpi)
            for raw in f:   # input events from the TV, until it disconnects
                line = raw.decode(errors="replace").strip()
                if line.startswith("p "):
                    self.send(b"P", line[2:40].encode())
                elif line.startswith("s "):
                    log(f"[{self.addr[0]}] TV: {line[2:200]}")
                else:
                    self.forward(line)
        except Problem as e:
            self.info(str(e))
            time.sleep(1)
        except (OSError, EOFError, ValueError, subprocess.TimeoutExpired) as e:
            log(f"[{self.addr[0]}] ended: {e!r}")
        finally:
            self.close()

    def start(self, w, h, dpi):
        self.info("Starting the stream on the phone...")
        self.serial = adb_target()
        ensure_server(self.serial)
        before = stream_displays()
        scid = secrets.randbits(31)
        args = [
            f"scid={scid:08x}", "log_level=info", "tunnel_forward=true", "control=false",
            "send_device_meta=false", f"new_display={w}x{h}/{dpi}",
            "video_codec=h264", f"video_bit_rate={VIDEO_BIT_RATE}", "max_fps=60",
            *([f"video_codec_options={VIDEO_CODEC_OPTIONS}"] if VIDEO_CODEC_OPTIONS else []),
            "audio=true", "audio_codec=raw", "audio_dup=false",
        ]
        cmd = (f"CLASSPATH={SERVER_DEVICE} app_process / com.genymobile.scrcpy.Server {SCRCPY} "
               + " ".join(args))
        self.proc = subprocess.Popen(["adb", "-s", self.serial, "shell", cmd],
                                     stdout=sys.stdout, stderr=subprocess.STDOUT)
        r = sh("adb", "-s", self.serial, "forward", "tcp:0", f"localabstract:scrcpy_{scid:08x}")
        self.fport = int(r.stdout.strip())
        video = self.connect(first=True)
        audio = self.connect(first=False)
        vcodec = struct.unpack(">I", recv_exact(video, 4))[0]
        if vcodec in (0, 1):
            raise Problem("The phone could not start the video encoder.")
        self.send(b"C", b"v" + struct.pack(">I", vcodec))
        acodec = struct.unpack(">I", recv_exact(audio, 4))[0]
        if acodec in (0, 1):
            log("no audio from the phone (code", acodec, ")")
            audio = None
        else:
            self.send(b"C", b"a" + struct.pack(">I", acodec))
        threading.Thread(target=self.pump, args=(video, b"V"), daemon=True).start()
        if audio:
            threading.Thread(target=self.pump, args=(audio, b"A"), daemon=True).start()
        for _ in range(30):
            new = stream_displays() - before
            if new:
                display = min(new, key=int)
                with open(DISPLAY_FILE, "w") as fh:
                    fh.write(display + "\n")
                log(f"[{self.addr[0]}] streaming display {display} at {w}x{h}")
                poke_dockstationd()
                return
            time.sleep(0.2)
        raise Problem("The phone did not create the virtual screen.")

    def connect(self, first):
        """Connect to the server through the adb forward (it needs a moment to start)."""
        end = time.time() + 10
        while time.time() < end and not self.closed.is_set():
            s = socket.create_connection(("127.0.0.1", self.fport), timeout=5)
            try:
                if first:
                    recv_exact(s, 1)   # dummy byte: the server is really there
                s.settimeout(None)
                self.sockets.append(s)
                return s
            except (OSError, EOFError):
                s.close()
                time.sleep(0.2)
        raise Problem("The stream server on the phone did not start.")

    def pump(self, sock, kind):
        """scrcpy packets -> TV messages."""
        frames = size_sum = 0
        since = time.time()
        try:
            while True:
                head = recv_exact(sock, 12)
                if head[0] & 0x80:   # session: (new) video size
                    _, w, h = struct.unpack(">III", head)
                    self.send(b"S", struct.pack(">II", w, h))
                    continue
                pts, size = struct.unpack(">QI", head)
                data = recv_exact(sock, size)
                flags = (1 if pts >> 62 & 1 else 0) | (2 if pts >> 61 & 1 else 0)
                self.send(kind, struct.pack(">BQ", flags, pts & ((1 << 61) - 1)) + data)
                if kind == b"V":
                    frames += 1
                    size_sum += size
                    if time.time() - since >= 10:
                        secs = time.time() - since
                        log(f"[{self.addr[0]}] phone: encoder {frames / secs:.0f} fps, "
                            f"{size_sum * 8 / secs / 1e6:.1f} Mbit/s")
                        frames = size_sum = 0
                        since = time.time()
        except (OSError, EOFError):
            pass
        finally:
            self.close()

    def forward(self, line):
        if not EVENT.fullmatch(line):
            return
        if self.input is None:
            with open(TOKEN_FILE) as f:
                token = f.read().strip()
            self.input = socket.create_connection(("127.0.0.1", INPUT_PORT), timeout=3)
            self.input.sendall(f"auth {token}\n".encode())
        self.input.sendall((line + "\n").encode())

    def close(self):
        if self.closed.is_set():
            return
        self.closed.set()
        for s in [self.conn, self.input] + self.sockets:
            if not s:
                continue
            try:   # shutdown first: close() alone keeps the connection open while handle()'s
                s.shutdown(socket.SHUT_RDWR)   # reader (makefile) still refers to it
            except OSError:
                pass
            s.close()
        if self.proc:
            self.proc.terminate()
        if self.fport:
            sh("adb", "-s", self.serial, "forward", "--remove", f"tcp:{self.fport}")
        with Session.lock:
            if Session.current is self:
                Session.current = None
                try:
                    os.remove(DISPLAY_FILE)
                except FileNotFoundError:
                    pass
                poke_dockstationd()
        log(f"[{self.addr[0]}] disconnected")


def discovery():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("0.0.0.0", PORT))
    name = sh("getprop", "ro.product.model").stdout.strip() or "phone"
    while True:
        data, addr = s.recvfrom(512)
        if data.strip() == b"dockstation?":
            s.sendto(f"dockstation {name}".encode(), addr)


def serve():
    stream_key()
    try:
        os.remove(DISPLAY_FILE)   # left over from a crash
    except FileNotFoundError:
        pass
    threading.Thread(target=discovery, daemon=True).start()
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("0.0.0.0", PORT))
    srv.listen(4)
    log(f"listening on port {PORT}")
    while True:
        conn, addr = srv.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        threading.Thread(target=Session(conn, addr).handle, daemon=True).start()


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "run":
        serve()
    elif what == "key":
        print(stream_key())
    elif what == "check":
        try:
            print(adb_target())
        except Problem as e:
            print(e, file=sys.stderr)
            sys.exit(1)
    else:
        print("usage: stream.py run|key|check", file=sys.stderr)
        sys.exit(2)
