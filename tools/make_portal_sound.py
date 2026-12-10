#!/usr/bin/env python3
"""Caster's Rod portal sound: a deep bass burst with reverb.
    python3 tools/make_portal_sound.py out.wav [reverb_mix=0.35] [reverb_decay=0.45] [boom_decay=0.32] [tail_s=2.0]
The shipped portal_open.ogg: python3 tools/make_portal_sound.py portal.wav 0.35 0.22 0.2 0.7, then
    ffmpeg -i portal.wav -ac 1 -c:a libvorbis -q:a 5 source/mods/MagicRods/portal_open.ogg"""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
rng = np.random.default_rng(5)
MIX = float(sys.argv[2]) if len(sys.argv) > 2 else 0.35
DECAY = float(sys.argv[3]) if len(sys.argv) > 3 else 0.45
d = 0.9
t = np.arange(int(d * SR)) / SR

# the boom: a sine that drops 110 -> 40 Hz, quick rise, ~0.35 s body
f = 40 + 70 * np.exp(-t / 0.07)
BOOM = float(sys.argv[4]) if len(sys.argv) > 4 else 0.32
boom = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.minimum(1, t / 0.004) * np.exp(-t / BOOM)
# warmth so small speakers still hear it: gentle saturation adds the 2nd/3rd overtones
warm = np.tanh(5.0 * boom) / np.tanh(5.0)
# the punch: a short, dark noise thump at the start
punch = signal.sosfilt(signal.butter(2, [120 / (SR / 2), 900 / (SR / 2)], "band", output="sos"), rng.standard_normal(len(t))) * np.exp(-t / 0.03)
punch /= np.max(np.abs(punch))
dry = 0.7 * boom + 0.55 * warm + 0.45 * punch

# reverb: dark, long-ish tail
tail = float(sys.argv[5]) if len(sys.argv) > 5 else 2.0
x = np.concatenate([dry, np.zeros(int(tail * SR))])
n = int(2.2 * SR)
ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (DECAY * SR))
ir[:int(0.012 * SR)] = 0                                   # a short gap before the room answers
ir = signal.sosfilt(signal.butter(2, 1800 / (SR / 2), "low", output="sos"), ir)
ir /= np.sqrt((ir ** 2).sum())
wet = signal.fftconvolve(x, ir)[:len(x)]
x = x + MIX * 3.0 * wet
x = signal.sosfilt(signal.butter(2, 28 / (SR / 2), "high", output="sos"), x)   # nothing below hearing (saves headroom)
f2 = int(0.3 * SR)
x[-f2:] *= np.linspace(1, 0, f2) ** 2
x = x / np.max(np.abs(x)) * 10 ** (-1 / 20)
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print(sys.argv[1], "%.2f s" % (len(x) / SR))
