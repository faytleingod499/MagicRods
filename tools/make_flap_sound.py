#!/usr/bin/env python3
"""Fire Rod: one wing beat while flying up: a deep, billowing rush of air, like a large dragon's wing.
    python3 tools/make_flap_sound.py out.wav [seed=1] [fire=0.25] [length=0.75]
The shipped fire_flap_1/2/3.ogg: seeds 1, 2, 3 with the defaults, then
    ffmpeg -i flap.wav -ac 1 -c:a libvorbis -q:a 5 source/mods/MagicRods/fire_flap_<n>.ogg
Three slightly different beats are picked at random, so a run of flaps doesn't sound like a machine.

Layers (all synthesized):
  - the rush: dark noise (a band that opens from ~120-400 Hz up to ~200-1100 Hz at the peak of the stroke and closes
    again), swelling over ~0.15 s and dying away over ~0.4 s: the big push of air
  - the billow: the rush's loudness ripples a few times (8-14 ripples a second, slowing down), like a huge sheet of
    skin catching the air and flapping out
  - the weight: a very soft low swell under it (~45-70 Hz), felt more than heard
  - a faint lick of flame in the tail (low-level flame noise and two or three tiny crackles; `fire` sets how much)"""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
rng = np.random.default_rng(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
FIRE = float(sys.argv[3]) if len(sys.argv) > 3 else 0.25
D = float(sys.argv[4]) if len(sys.argv) > 4 else 0.75
N = int(D * SR)
t = np.arange(N) / SR

def swell(attack, decay, delay=0.0):
    tt = np.maximum(t - delay, 0.0)
    rise = np.sin(np.clip(tt / attack, 0, 1) * np.pi / 2) ** 2
    e = rise * np.exp(-np.maximum(tt - attack, 0.0) / decay)
    e[t < delay] = 0.0
    return e

# the rush: a band-pass that opens and closes with the stroke (processed in short overlapping blocks)
peak = rng.uniform(0.12, 0.18)
openness = np.exp(-((t - peak) / 0.14) ** 2)                 # 0..1, widest at the peak of the stroke
noise = rng.standard_normal(N + 4096)
rush = np.zeros(N)
win = 1024
hop = 256
w = np.hanning(win)
norm = np.zeros(N)
for i in range(0, N, hop):
    o = openness[min(i + win // 2, N - 1)]
    lo = 120 + 80 * o
    hi = 400 + 700 * o
    sos = signal.butter(2, [lo / (SR / 2), hi / (SR / 2)], "band", output="sos")
    seg = signal.sosfilt(sos, noise[i:i + win + 2048])[2048:2048 + win]
    n = min(win, N - i)
    rush[i:i + n] += seg[:n] * w[:n]
    norm[i:i + n] += w[:n]
rush /= np.maximum(norm, 1e-3)
rush /= np.max(np.abs(rush)) + 1e-9

# the billow: ripples that slow down as the wing finishes its stroke
rate = rng.uniform(10, 14) * np.exp(-t / 0.6) + 5
ph = 2 * np.pi * np.cumsum(rate) / SR + rng.uniform(0, 6.28)
billow = 1.0 - 0.35 * (0.5 + 0.5 * np.sin(ph)) * np.clip(t / 0.08, 0, 1)
rush *= billow * swell(peak, rng.uniform(0.32, 0.42))

# the weight: a very soft low swell
f0 = rng.uniform(45, 70)
weight = np.sin(2 * np.pi * f0 * t + rng.uniform(0, 6.28)) * swell(peak * 0.9, 0.18)

# a faint lick of flame in the tail
flame = signal.sosfilt(signal.butter(2, [400 / (SR / 2), 2500 / (SR / 2)], "band", output="sos"), rng.standard_normal(N))
flame = flame / (np.max(np.abs(flame)) + 1e-9) * swell(0.08, 0.2, peak)
cr = np.zeros(N)
for _ in range(rng.integers(2, 4)):
    at = int(rng.uniform(peak, peak + 0.3) * SR)
    k = int(0.003 * SR)
    c = rng.standard_normal(k) * np.exp(-np.arange(k) / (0.0005 * SR)) * rng.uniform(0.4, 1.0)
    cr[at:at + k] += c[:max(0, min(k, N - at))]
cr = signal.sosfilt(signal.butter(2, [1500 / (SR / 2), 10000 / (SR / 2)], "band", output="sos"), cr)
cr = cr / (np.max(np.abs(cr)) + 1e-9)

x = 1.0 * rush + 0.25 * weight + FIRE * (0.35 * flame + 0.5 * cr)
f = int(0.08 * SR)
x[-f:] *= np.linspace(1, 0, f) ** 2
x = signal.sosfilt(signal.butter(2, 30 / (SR / 2), "high", output="sos"), x)
x = x / np.max(np.abs(x)) * 10 ** (-1 / 20)
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print(sys.argv[1], "%.2f s" % D)
