#!/usr/bin/env python3
"""Play a YouTube video in a running Brave (remote debugging on :9222) and measure playback.

Usage: yt-bench.py <label> [video-id] [seconds] [quality]
Environment: YT_BLOCK_CODECS="av01,vp09,vp9" makes the page claim those codecs are unsupported
(like the h264ify extensions), so YouTube picks another format.
YT_FULLSCREEN=1 puts the video into full-screen mode (as if the person pressed "f").
Prints one JSON line: frames shown/dropped, playback progress, resolution, CPU used.
Runs inside Debian (needs python3-websocket). Brave must be started with
--remote-debugging-port=9222 --remote-allow-origins=* --autoplay-policy=no-user-gesture-required
"""
import json, os, sys, time, urllib.request
import websocket

LABEL = sys.argv[1]
VIDEO = sys.argv[2] if len(sys.argv) > 2 else "aqz-KE-bpKQ"   # Big Buck Bunny 4K 60fps (Blender)
SECONDS = int(sys.argv[3]) if len(sys.argv) > 3 else 30
QUALITY = sys.argv[4] if len(sys.argv) > 4 else "hd1080"
PORT = 9222
WATCH = ("brave", "virgl_test_server", "termux-x11", "app_process")   # processes whose CPU we count


def http(path, method="GET"):
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", method=method)
    return json.load(urllib.request.urlopen(req, timeout=10))


BLOCK = [c for c in os.environ.get("YT_BLOCK_CODECS", "").split(",") if c]
BLOCK_JS = """(() => { const block = %s;
  const bad = t => block.some(c => String(t).includes(c));
  const ms = window.MediaSource && MediaSource.isTypeSupported.bind(MediaSource);
  if (ms) MediaSource.isTypeSupported = t => !bad(t) && ms(t);
  const ct = HTMLMediaElement.prototype.canPlayType;
  HTMLMediaElement.prototype.canPlayType = function (t) { return bad(t) ? '' : ct.call(this, t); };
})()""" % json.dumps(BLOCK)


class Tab:
    def __init__(self, url):
        t = http("/json/new?about:blank", method="PUT")
        self.ws = websocket.create_connection(t["webSocketDebuggerUrl"], suppress_origin=True, timeout=30)
        self.id = 0
        self.tab_id = t["id"]
        if BLOCK:
            self.call("Page.addScriptToEvaluateOnNewDocument", {"source": BLOCK_JS})
        self.call("Page.navigate", {"url": url})

    def call(self, method, params):
        self.id += 1
        self.ws.send(json.dumps({"id": self.id, "method": method, "params": params}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == self.id:
                return msg.get("result")

    def js(self, expr):
        self.id += 1
        self.ws.send(json.dumps({"id": self.id, "method": "Runtime.evaluate",
                                 "params": {"expression": expr, "returnByValue": True, "awaitPromise": True,
                                            "userGesture": True}}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == self.id:
                return msg.get("result", {}).get("result", {}).get("value")

    def close(self):
        self.ws.close()
        try:
            http(f"/json/close/{self.tab_id}")
        except Exception:
            pass


def cpu_seconds():
    """Total user+system CPU seconds of the processes we care about."""
    tck = os.sysconf("SC_CLK_TCK")
    total = 0.0
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            cmd = open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\0", b" ").decode(errors="replace")
            if not any(w in cmd for w in WATCH):
                continue
            fields = open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()
            total += (int(fields[11]) + int(fields[12])) / tck
        except (OSError, IndexError, ValueError):
            pass
    return total


def wait_for(tab, expr, timeout=60):
    end = time.time() + timeout
    while time.time() < end:
        if tab.js(expr):
            return True
        time.sleep(1)
    return False


# YT_EMBED=1: YouTube's light embed player (as on other sites), filling the window.
tab = Tab(f"https://www.youtube-nocookie.com/embed/{VIDEO}?autoplay=1&mute=1" if os.environ.get("YT_EMBED")
          else f"https://www.youtube.com/watch?v={VIDEO}")
time.sleep(6)

# EU cookie consent: either a separate consent.* page or a dialog on youtube.com itself.
REJECT = """(() => { const b = [...document.querySelectorAll('button, tp-yt-paper-button')].find(
    x => /reject all|alle ablehnen/i.test((x.innerText || '') + ' ' + (x.getAttribute('aria-label') || '')));
    if (b) b.click(); return !!b; })()"""
for _ in range(3):
    if tab.js(REJECT):
        time.sleep(5)

if not wait_for(tab, "!!document.querySelector('video') && document.querySelector('video').readyState >= 2", 60):
    print(json.dumps({"label": LABEL, "error": "video did not load", "url": tab.js("location.href")}))
    tab.close(); sys.exit(1)

tab.js(f"""(() => {{ const p = document.getElementById('movie_player'); const v = document.querySelector('video');
    v.muted = true;
    if (p && p.setPlaybackQualityRange) p.setPlaybackQualityRange('{QUALITY}', '{QUALITY}');
    if (p && p.playVideo) p.playVideo(); else v.play(); return true; }})()""")
time.sleep(4)
for _ in range(5):   # a late consent dialog or autoplay block can leave it paused
    if not tab.js("document.querySelector('video').paused"):
        break
    tab.js(REJECT)
    tab.js("(() => { const p = document.getElementById('movie_player'); const v = document.querySelector('video'); v.muted = true; if (p && p.playVideo) p.playVideo(); else v.play(); return true; })()")
    time.sleep(3)
if os.environ.get("YT_FULLSCREEN"):   # YouTube's "f" key, as a real key press (pages may refuse scripted full screen)
    tab.call("Page.bringToFront", {})
    for kind in ("keyDown", "keyUp"):
        tab.call("Input.dispatchKeyEvent", {"type": kind, "key": "f", "code": "KeyF", "text": "f" if kind == "keyDown" else "",
                                            "windowsVirtualKeyCode": 70, "nativeVirtualKeyCode": 70})
time.sleep(4)   # let quality switch and buffering settle

sample = """(() => { const v = document.querySelector('video'); const q = v.getVideoPlaybackQuality();
    const p = document.getElementById('movie_player');
    return {t: v.currentTime, total: q.totalVideoFrames, dropped: q.droppedVideoFrames,
            w: v.videoWidth, h: v.videoHeight, paused: v.paused, shown: v.clientWidth + 'x' + v.clientHeight,
            codec: p && p.getStatsForNerds ? (p.getStatsForNerds().codecs || null) : null,
            quality: p && p.getPlaybackQuality ? p.getPlaybackQuality() : null}; })()"""
# Frames actually presented (requestVideoFrameCallback), comparable across browsers.
tab.js("""(() => { const v = document.querySelector('video'); window.__shown = 0; window.__count = true;
    const cb = () => { if (window.__count) window.__shown++; v.requestVideoFrameCallback(cb); };
    v.requestVideoFrameCallback(cb); return true; })()""")
a, c0, w0 = tab.js(sample), cpu_seconds(), time.time()
time.sleep(SECONDS)
b, c1, w1 = tab.js(sample), cpu_seconds(), time.time()
presented = tab.js("(() => { window.__count = false; return window.__shown; })()")

wall = w1 - w0
frames = b["total"] - a["total"]
dropped = b["dropped"] - a["dropped"]
print(json.dumps({
    "label": LABEL, "video": f"{b['w']}x{b['h']}", "yt_quality": b["quality"],
    "codec": b.get("codec"), "on_page": b.get("shown"),
    "seconds": round(wall, 1), "played_seconds": round(b["t"] - a["t"], 1),
    "frames": frames, "dropped": dropped,
    "shown_fps": round((frames - dropped) / wall, 1),
    "presented_fps": round(presented / wall, 1) if presented is not None else None,
    "dropped_pct": round(100 * dropped / frames, 1) if frames else None,
    "cpu_cores_used": round((c1 - c0) / wall, 2),
}))
tab.close()
