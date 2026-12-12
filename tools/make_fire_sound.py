#!/usr/bin/env python3
"""Fire Rod: a low, crackling fireplace loop (seamless).
    python3 tools/make_fire_sound.py out.wav [seconds=20] [seed=3] [crackle=1.0] [whoosh=0.0] [rumble=0.0]
The shipped fire_crackle.ogg: python3 tools/make_fire_sound.py fire.wav 20 3 1.0 0.0 0.0, then
    ffmpeg -i fire.wav -ac 1 -c:a libvorbis -q:a 4 source/mods/MagicRods/fire_crackle.ogg

Layers (all made from noise, nothing recorded):
  - the bed: an optional deep, soft rumble (noise under ~140 Hz) whose loudness drifts slowly; off in the shipped sound
    (the user: "theres still this really deep rumble in the background")
  - the flames: an optional dark whoosh (noise 150-900 Hz) flickering a few times a second; off in the shipped sound
    (the user heard it as "a fast wind noise in the background")
  - the crackles: short wood snaps (a few ms of filtered noise with a tiny body), mostly soft, now and then a louder pop,
    sometimes in quick little runs; kept warm (nothing bright above ~5 kHz) so the whole thing stays low
Everything is placed on a circle (filters run over the loop three times, the middle copy kept; events wrap around), so
the end flows into the start with no seam."""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
D = float(sys.argv[2]) if len(sys.argv) > 2 else 20.0
rng = np.random.default_rng(int(sys.argv[3]) if len(sys.argv) > 3 else 3)
CRACKLE = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
WHOOSH = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
RUMBLE = float(sys.argv[6]) if len(sys.argv) > 6 else 0.0
N = int(D * SR)

def circ_filter(x, sos):
    """Filter as if x repeated forever: run over three copies, keep the middle one."""
    y = signal.sosfilt(sos, np.concatenate([x, x, x]))
    return y[len(x):2 * len(x)]

def band(lo, hi, order=2):
    return signal.butter(order, [lo / (SR / 2), hi / (SR / 2)], "band", output="sos")

def low(f, order=2):
    return signal.butter(order, f / (SR / 2), "low", output="sos")

def slow_env(rate_hz, depth, base):
    """A smooth random loudness curve that loops (random noise, low-passed on the circle)."""
    k = max(4, int(D * rate_hz * 4))
    pts = rng.standard_normal(k)
    # periodic interpolation through the points
    xs = np.arange(N) / N * k
    i = np.floor(xs).astype(int)
    f = xs - i
    f = f * f * (3 - 2 * f)
    e = pts[i % k] * (1 - f) + pts[(i + 1) % k] * f
    e = e / (np.max(np.abs(e)) + 1e-9)
    return np.clip(base + depth * e, 0.0, None)

# the bed: deep rumble
bed = circ_filter(rng.standard_normal(N), low(140, 4))
bed = circ_filter(bed, signal.butter(2, 35 / (SR / 2), "high", output="sos"))
bed /= np.max(np.abs(bed)) + 1e-9
bed *= slow_env(0.25, 0.3, 0.75)

# the flames: dark whoosh, flickering
fl = circ_filter(rng.standard_normal(N), band(150, 900))
fl /= np.max(np.abs(fl)) + 1e-9
fl *= slow_env(3.0, 0.5, 0.55) * slow_env(0.25, 0.3, 0.7)

# the crackles
cr = np.zeros(N)
def snap(at, amp, length_ms, bright):
    n = int(length_ms / 1000 * SR)
    t = np.arange(n) / SR
    burst = rng.standard_normal(n) * np.exp(-t / (length_ms / 1000 / 4))
    burst = signal.sosfilt(band(300, bright), burst)
    # a tiny low "tock" body under bigger snaps
    body = np.sin(2 * np.pi * rng.uniform(140, 260) * t) * np.exp(-t / 0.012) * (0.6 if amp > 0.5 else 0.25)
    s = (burst / (np.max(np.abs(burst)) + 1e-9) + body) * amp
    idx = (at + np.arange(n)) % N
    np.add.at(cr, idx, s)

t = 0.0
while t < D:
    t += rng.exponential(0.11 / CRACKLE)
    if rng.random() < 0.12:                      # a little run of snaps
        k = rng.integers(3, 7)
        at = t
        for _ in range(k):
            snap(int(at * SR) % N, rng.uniform(0.15, 0.45), rng.uniform(3, 9), rng.uniform(2500, 4500))
            at += rng.uniform(0.012, 0.05)
    else:
        loud = rng.random() < 0.08               # now and then a bigger pop
        amp = rng.uniform(0.55, 1.0) if loud else rng.uniform(0.06, 0.3)
        snap(int(t * SR) % N, amp, rng.uniform(6, 16) if loud else rng.uniform(2, 7), rng.uniform(1800, 4000) if loud else rng.uniform(2500, 5000))
cr = circ_filter(cr, low(5000, 2))
cr /= np.max(np.abs(cr)) + 1e-9

# a short, dark room so the snaps sit in the fire instead of on top of it (circular convolution)
n_ir = int(0.25 * SR)
ir = rng.standard_normal(n_ir) * np.exp(-np.arange(n_ir) / (0.06 * SR))
ir = signal.sosfilt(low(2500), ir)
ir /= np.sqrt((ir ** 2).sum())
wet = np.real(np.fft.ifft(np.fft.fft(cr) * np.fft.fft(ir, N)))

x = 0.5 * RUMBLE * bed + 0.32 * WHOOSH * fl + 0.45 * cr + 0.18 * wet / (np.max(np.abs(wet)) + 1e-9)
x = x / np.max(np.abs(x)) * 0.85
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print("wrote", sys.argv[1], round(D, 1), "s")
