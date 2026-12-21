#!/usr/bin/env python3
"""Spectrum for the XMB: captures the default sink monitor, prints one line of 32 band levels (0-100) per frame.
Optional: needs numpy and parec (pulseaudio-utils / pipewire-pulse). Without them it exits and the menu just has no waves."""
import signal, subprocess, sys
try:
    import numpy as np
except ImportError:
    sys.exit(0)

RATE, HOP, WIN, BANDS = 48000, 1600, 2048, 32
try:
    proc = subprocess.Popen(
        ["parec", "-d", "@DEFAULT_MONITOR@", "--format=s16le", f"--rate={RATE}", "--channels=1", "--latency-msec=30"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
except FileNotFoundError:
    sys.exit(0)

def bye(*_):
    proc.terminate()
    sys.exit(0)
signal.signal(signal.SIGTERM, bye)
signal.signal(signal.SIGINT, bye)

freqs = np.fft.rfftfreq(WIN, 1 / RATE)
edges = np.geomspace(40, 16000, BANDS + 1)
idx = [(int(np.searchsorted(freqs, lo)), max(int(np.searchsorted(freqs, lo)) + 1, int(np.searchsorted(freqs, hi))))
       for lo, hi in zip(edges[:-1], edges[1:])]
tilt = np.linspace(0, 14, BANDS)               # lift the highs: music energy falls off with frequency
hann = np.hanning(WIN)
buf = np.zeros(WIN)
prev = np.zeros(BANDS)
peak = 0.3                                     # running loudest level, for auto-gain

try:
    while True:
        raw = proc.stdout.read(HOP * 2)
        if len(raw) < HOP * 2:
            break
        buf = np.concatenate((buf[HOP:], np.frombuffer(raw, dtype=np.int16) / 32768.0))
        mag = np.abs(np.fft.rfft(buf * hann)) / (WIN / 4)
        lv = np.array([mag[a:b].max() for a, b in idx])
        db = 20 * np.log10(lv + 1e-9) + tilt
        cur = np.clip((db + 54) / 54, 0, 1)
        peak = max(cur.max(), peak * 0.997, 0.3)
        cur = np.clip(cur * (0.92 / peak), 0, 1)
        prev = np.maximum(cur, prev * 0.80)    # fast attack, smooth fall
        print(" ".join(str(int(v * 100)) for v in prev), flush=True)
except (BrokenPipeError, KeyboardInterrupt):
    pass
finally:
    proc.terminate()
