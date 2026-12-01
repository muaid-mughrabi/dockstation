#!/data/data/com.termux/files/usr/bin/python3
"""Finds Chromecasts (and other Google Cast receivers) on the Wi-Fi. Runs inside Termux.

  cast.py find     one line per receiver: "<ip> <name>", the last one used first

mDNS (_googlecast._tcp.local) as a "legacy unicast" query: sent from an ordinary port, so the
receivers answer straight to it and the phone needs no multicast reception (which Android filters).
Only the Python standard library.
"""
import os
import random
import socket
import struct
import sys
import time

SERVICE = "_googlecast._tcp.local"
LAST = os.path.expanduser("~/.dockstation/cast-target")   # "<ip> <name>" of the last one used
WAIT = 2.0


def encode_name(name):
    out = b""
    for part in name.split("."):
        out += bytes([len(part)]) + part.encode()
    return out + b"\0"


def read_name(data, pos):
    """A DNS name at pos (with compression); returns (name, position after it)."""
    labels, end, jumps = [], None, 0
    while True:
        n = data[pos]
        if n & 0xC0 == 0xC0:
            if end is None:
                end = pos + 2
            pos = ((n & 0x3F) << 8) | data[pos + 1]
            jumps += 1
            if jumps > 20:
                raise ValueError("name loop")
            continue
        pos += 1
        if n == 0:
            break
        labels.append(data[pos:pos + n].decode("utf-8", "replace"))
        pos += n
    return ".".join(labels), end if end is not None else pos


def parse(data):
    """All resource records of a DNS message: [(name, type, rdata, message, rdata offset)]."""
    _, _, qd, an, ns, ar = struct.unpack("!6H", data[:12])
    pos = 12
    for _ in range(qd):
        _, pos = read_name(data, pos)
        pos += 4
    records = []
    for _ in range(an + ns + ar):
        name, pos = read_name(data, pos)
        rtype, _, _, length = struct.unpack("!HHIH", data[pos:pos + 10])
        pos += 10
        records.append((name.lower(), rtype, data[pos:pos + length], pos))
        pos += length
    return records


def txt(rdata):
    values, pos = {}, 0
    while pos < len(rdata):
        n = rdata[pos]
        item = rdata[pos + 1:pos + 1 + n].decode("utf-8", "replace")
        pos += 1 + n
        key, _, value = item.partition("=")
        values[key] = value
    return values


def local_ip():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect(("192.0.2.1", 9))   # no packet is sent; picks the Wi-Fi address
        return s.getsockname()[0]


def find():
    query = struct.pack("!6H", random.randint(1, 65535), 0, 1, 0, 0, 0)
    query += encode_name(SERVICE) + struct.pack("!HH", 12, 1)   # PTR, IN
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(local_ip()))
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)
    found = {}   # ip -> name
    deadline = time.monotonic() + WAIT
    sock.sendto(query, ("224.0.0.251", 5353))
    resent = False
    while (left := deadline - time.monotonic()) > 0:
        if not resent and left < WAIT / 2:   # one repeat: the first packet can get lost on Wi-Fi
            sock.sendto(query, ("224.0.0.251", 5353))
            resent = True
        sock.settimeout(min(left, WAIT / 2))
        try:
            data, (src, _) = sock.recvfrom(9000)
        except socket.timeout:
            continue
        try:
            records = parse(data)
        except (ValueError, IndexError, struct.error):
            continue
        name, addr = None, None
        for _, rtype, rdata, _ in records:
            if rtype == 16:   # TXT: fn = friendly name
                name = txt(rdata).get("fn") or name
            elif rtype == 1 and len(rdata) == 4:
                addr = socket.inet_ntoa(rdata)
        if name is not None or any(r[1] == 12 and SERVICE in r[0] for r in records):
            found[addr or src] = name or "Chromecast"
    sock.close()
    return found


def main():
    if sys.argv[1:] != ["find"]:
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    found = find()
    try:
        with open(LAST) as f:
            last_ip = f.read().split()[0]
    except (OSError, IndexError):
        last_ip = None
    for ip in sorted(found, key=lambda ip: ip != last_ip):
        print(ip, found[ip])
    sys.exit(0 if found else 1)


if __name__ == "__main__":
    main()
