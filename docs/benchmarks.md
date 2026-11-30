# Benchmarks

## YouTube in Brave: normal (CPU) vs GPU mode (VirGL) — 2026-11-28

Video: Big Buck Bunny 60 fps (`aqz-KE-bpKQ`), muted, 30 s measured after warm-up, throw-away
profile. Measured with `termux/yt-compare.sh` + `debian/tools/yt-bench.py` (browser's own
`getVideoPlaybackQuality()` counters; CPU = Brave + X server + VirGL processes).

### Window 1280x800

| quality | mode | shown fps | dropped | CPU cores |
|---|---|---|---|---|
| 720p | normal | **57.7** | **3.9 %** | **1.82** |
| 720p | GPU | 56.1 | 6.5 % | 2.20 |
| 1080p | normal | **55.5** | **7.5 %** | **2.15** |
| 1080p | GPU | 54.6 | 8.8 % | 2.56 |

### Maximised window (2560x1440)

| quality | mode | shown fps | dropped |
|---|---|---|---|
| 720p | normal | 35.8 | 40.4 % |
| 720p | GPU | 31.3 | 47.8 % |
| 1080p | GPU | 31.9 | 46.8 % |

### Conclusions

- GPU mode does not help video: decoding is on the CPU either way, and VirGL adds a copy.
  Normal Brave is as smooth or smoother and uses less CPU.
- The limit is the window size, not the video resolution: 720p and 1080p behave the same,
  but a maximised 2560x1440 window drops ~40 % of frames. Every frame of the window is copied
  to the X server in full (no shared memory between Brave in proot and the X server in Termux).
- For smooth video: keep the window around 1280x800 (or half the screen), or use the
  Android YouTube app (hardware decoding) for full-screen video.

### Benchmark pitfalls hit

- `2> >(grep ...)` around `proot-distro login` deadlocks (proot waits for the filter, the
  filter waits for proot). Fixed in `yt-compare.sh` and `in-session.sh`.
- A fresh profile meets YouTube's EU cookie dialog on youtube.com itself (not only
  consent.youtube.com) and stays paused; the bench clicks "Reject all" and retries play.

## YouTube in Brave on the TV stream — 2026-11-28, evening

Same video and tool (`MODES=cpu`), Brave's own counters; the relay and the TV app log the
encoder's and the TV's frame rates. During these runs Gmail (1.6 cores) and another app (0.9) were
busy in the background, so all numbers are lower than in the morning.

| window | stream | Brave shown fps | dropped | phone encoder fps | TV shown fps |
|---|---|---|---|---|---|
| maximised 1920x1080, 1080p | TV | 19.3 | 68 % | 20–28 | = encoder |
| 1280x720, 720p | TV | 24.4 | 59 % | 31–33 | = encoder |
| 1280x720, 720p | none | 29.1 | 52 % | — | — |

- The stream passes on every frame Linux draws (TV shown = encoder), network round trip 5–10 ms,
  hardware decoder with low-latency mode on the TV. Video smoothness is limited where it is on the
  cable: Brave in proot copying each frame to the X server.
- The stream costs ~15–20 % of Brave's frame rate (encoding and the extra display).
- Background apps on the phone matter a lot: close them for video.

## mpv in Termux (native, hardware decoding) vs Brave in Debian — 2026-11-28, night

Why is video smooth in Android apps but not in Brave? Test: mpv running natively in Termux
(not in proot), drawing into the same X server, full screen 1920x1080, Big Buck Bunny 1080p60,
20 s per run, mpv's own counters; CPU = mpv process (+ X server where noted). Same evening, same
background load as the TV-stream runs above.

| player | codec | decoder | shown fps | dropped | CPU cores |
|---|---|---|---|---|---|
| mpv, no output (decode only) | H.264 / VP9 / AV1 | phone's hardware (MediaCodec) | 60 | 0 | 0.26 |
| mpv, no output (decode only) | H.264 / VP9 / AV1 | software | 60 | 0 | 0.69–0.94 |
| mpv-x, full screen on X | H.264 / VP9 / AV1 | hardware or software | **60** | **0** | 1.40–1.49 (+0.07 X server) |
| mpv-x, streamed from YouTube | AV1 1080p60 | hardware | **60** | **0** | 1.48 |
| Brave in Debian, maximised | (YouTube's choice) | software | 19 | 68 % | 2.2 |

- Decoding is not what makes Brave slow: even software decoding of 1080p60 AV1 needs under one
  core natively. The hardware decoder (`--hwdec=mediacodec-copy`, Android's MediaCodec through
  FFmpeg; allowed for Termux programs, unlike `/dev/video*`) cuts that to a quarter.
- The cost is in getting frames to the screen from inside proot: Brave cannot share memory with
  the X server across proot and copies every frame, and proot intercepts every system call.
  mpv on the Termux side uses shared memory (X server 0.07 cores).
- Packages: `mpv-x` (x11-repo; the plain `mpv` package has no X11 output), `yt-dlp` updated with
  pip (the packaged one was too old: YouTube answered 403).

## Browsers compared, and why YouTube is slow in Brave — 2026-11-29

X had a real 1920x1080 60 Hz screen (a scrcpy virtual display; headless Termux:X11 runs at
29.9 Hz and would cap browsers at 30 fps). Test page: the same 1080p60 VP9 clip in a full-window
`<video>`, frames counted with `requestVideoFrameCallback` (actually shown) over 20 s.

| browser | runs | full screen 1920x1080 | window 1280x720 |
|---|---|---|---|
| GNOME Web 50 (WebKitGTK) | native in Termux | **58 fps, 0 % dropped** | **58 fps, 0 %** |
| Brave 158 | Debian (proot) | 45 fps, 28 % | 52 fps, 0 % |
| Falkon 26.04 (QtWebEngine 6.11 = Chromium 140) | native in Termux | 16 fps, 82 % | 33 fps, 64 % |
| Firefox 152 | native in Termux | 24 fps (fixed cap) | 24 fps |

YouTube itself in Brave (maximised window, `yt-bench.py`, which now reports the codec):

| codec YouTube sent | shown fps | dropped |
|---|---|---|
| AV1 (399) | 16.0–16.3 | 73 % |
| VP9 (303) | 16.6–16.9 | 72 % |

- Shared memory is not missing: Termux:X11 offers MIT-SHM 1.2 (memory handed over through the
  X connection, works across proot), and Brave reaches 45–52 fps on the plain page.
- The codec does not matter on YouTube (AV1 ≈ VP9). The YouTube page itself costs Brave about
  two thirds of its frames: without GPU acceleration the page around the video (progress bar,
  controls, overlays) is composited in software for every frame. YouTube's full-screen mode could
  not be triggered from the benchmark; the embed player needs a real embedding site.
- `yt-bench.py` options added: `YT_BLOCK_CODECS` (h264ify-style), `YT_FULLSCREEN`, `YT_EMBED`.
- Falkon's poor result and Firefox's fixed 24 fps were not investigated further.

## YouTube only: Brave vs GNOME Web vs mpv — 2026-11-29

Big Buck Bunny 1080p60 on youtube.com, X at 1920x1080 60 Hz, frames actually presented
(`requestVideoFrameCallback`) over 20–30 s. GNOME Web measured with a user script in a throw-away
profile (`user-javascript.js`, result read from the window title: it may not send to http://127.0.0.1
from an https page); Brave with `yt-bench.py` (now also reports `presented_fps`).

| how | codec | presented fps |
|---|---|---|
| Brave (Debian, proot), YouTube page | VP9 / AV1 | **16** (16.0–18.1, also in YouTube's full-screen mode) |
| GNOME Web 50 (native in Termux), YouTube page | VP9 | **43–44** |
| mpv-x (native, phone's hardware decoder), streamed by yt-dlp | AV1 | **60**, 0 dropped |

- GNOME Web needs no proot and plays YouTube 2.5× smoother than Brave; still not 60.
- Only mpv reaches a full 60 fps (hardware decoding, no web page to composite).

## YouTube in Brave on the phone's GPU (Turnip on KGSL) — 2026-11-30

YouTube 1080p60 (AV1), Brave maximised on the monitor at 2560x1440, `yt-bench.py` (`MODES=... yt-compare.sh`),
Mesa 26.0.6 built by `debian/gpu-turnip.sh`.

| mode | presented fps | shown fps | dropped | CPU (cores) |
|---|---|---|---|---|
| CPU (no GPU) | 8.7 | — | 81.2 % | 2.45 |
| `turnip` (Zink, OpenGL on Vulkan) | 30.5 | 40.6 | 32.4 % | — |
| `turnip --use-angle=vulkan` | **45.3** | 55.3 | 7.8 % | 2.21 |

- Decoding stays on the CPU; the gain is drawing and compositing at monitor size.
- Brave's default since then adds `--disable-gpu-rasterization` (see setup log 29); not measured
  separately, felt smoother in use.

## Blender 4.3 (Debian) on the phone's GPU — 2026-11-30

`debian/tools/blender-bench.py`: a generated scene (48 subdivided monkey heads in metal, glass and
plastic, glossy floor, area light + sun), Blender 4.3.2 from Debian 13, GPU through
`turnip` (Zink on Turnip: "OpenGL 4.6, Adreno 740"). Phone on battery, Linux on the phone screen.

**Final render, 1920x1080, 64 samples**

| engine | device | time |
|---|---|---|
| EEVEE (ray tracing on) | GPU (Adreno 740) | **16.5 s** |
| Cycles | CPU (8 threads) | **587 s** (9 min 47 s) |

- Cycles cannot use this GPU on any system: its GPU backends are CUDA, OptiX, HIP, oneAPI and
  Metal. So "Cycles" here is always the CPU.
- EEVEE on the CPU alone (Debian's llvmpipe) did not run: Blender died with "Illegal instruction".

**Live viewport, 918x2178 (≈ Full HD in pixels), the view orbiting for 20 s**

| viewport shading | frames/s |
|---|---|
| Rendered (EEVEE, ray tracing) | 6.0 |
| Material Preview | 8.0 |
| Solid | 23.2 |

**Blender's own Android build:** the tablet demo APK from blender.org
(`blender-demo-bcon26-10-02.apk`, Blender 5.3.0-alpha, 2.35 GB, signed with the Android debug key)
installed, but crashed natively (SIGSEGV) within 3 s at every start, with and without a file; its
crash report had no backtrace. No comparison possible on this phone.
