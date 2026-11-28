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
