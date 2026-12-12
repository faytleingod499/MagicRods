#!/usr/bin/env python3
"""Fire Rod: a crackling fireplace loop (seamless), modeled on the measured traits of a reference fireplace recording
the user picked. Nothing from that recording is used: only numbers measured from it (rates, durations, levels, and its
1/3-octave spectrum in tools/fire_ref_ltas.npy).
    python3 tools/make_fire_sound.py out.wav [seconds=20] [seed=3] [ltas=tools/fire_ref_ltas.npy] [low_db=0]
low_db turns everything under ~250 Hz up or down after matching (0 = like the reference, -12 = almost no low warmth).
The shipped fire_crackle.ogg (the user picked version B, the low end turned way down):
    python3 tools/make_fire_sound.py fire.wav 20 3 tools/fire_ref_ltas.npy -14
    ffmpeg -i fire.wav -ac 1 -c:a libvorbis -q:a 4 source/mods/MagicRods/fire_crackle.ogg

Measured from the reference (first 60 s / whole 297 s):
  - crackles: ~25 per second, very short (half-width ~0.8 ms, 0.5-1.6), bright (centroid ~5.7 kHz), clustered: half of
    the gaps are under 30 ms (gaps p10/50/90 = 12 / 28 / 85 ms); loudness spread p10 : p50 : p90 : max ~ 0.55 : 1 : 3 : 15
  - a soft, steady low warmth around 90 Hz (loudness varies only ~10% over half seconds: no "breathing" rumble)
  - a faint, steady hiss between crackles
Everything is placed on a circle (filters over three copies, events wrap), so the end flows into the start."""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
D = float(sys.argv[2]) if len(sys.argv) > 2 else 20.0
rng = np.random.default_rng(int(sys.argv[3]) if len(sys.argv) > 3 else 3)
LTAS = sys.argv[4] if len(sys.argv) > 4 else "tools/fire_ref_ltas.npy"
LOW_DB = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
N = int(D * SR)

def circ(x, sos):
    y = signal.sosfilt(sos, np.concatenate([x, x, x]))
    return y[len(x):2 * len(x)]

def bp(lo, hi, o=2):
    return signal.butter(o, [lo / (SR / 2), hi / (SR / 2)], "band", output="sos")

# --- crackles: clusters of tiny bright clicks ---
cr = np.zeros(N)
def click(at, amp):
    n = int(rng.uniform(0.0015, 0.004) * SR)
    t = np.arange(n) / SR
    tau = rng.uniform(0.00025, 0.0009)                  # half-width ~0.8 ms
    c = rng.standard_normal(n) * np.exp(-t / tau)
    idx = (at + np.arange(n)) % N
    np.add.at(cr, idx, c * amp)

t = 0.0
while t < D:
    t += rng.exponential(1.0 / 18.0)                      # ~18 clusters a second ...
    k = 1 + rng.poisson(1.1)                              # ... of ~2.1 clicks (some too quiet to count: ~24 a second counted, like the reference)
    at = t
    base = np.exp(rng.normal(0.0, 0.85))                  # the cluster's loudness
    if rng.random() < 0.02:
        base *= rng.uniform(4.0, 8.0)                     # now and then a loud pop
    for _ in range(k):
        click(int(at * SR) % N, base * np.exp(rng.normal(0.0, 0.45)))
        at += rng.uniform(0.01, 0.05)
cr = circ(cr, bp(1500, 14000, 2))

# --- the faint steady hiss between crackles ---
hiss = circ(rng.standard_normal(N), bp(2000, 12000, 2))

# --- the soft steady low warmth (~90 Hz), loudness wandering only ~10% ---
low = circ(rng.standard_normal(N), bp(45, 200, 2))
k = int(D * 2)
pts = 1.0 + 0.12 * rng.standard_normal(k)
xs = np.arange(N) / N * k
i = np.floor(xs).astype(int); f = xs - i; f = f * f * (3 - 2 * f)
low *= pts[i % k] * (1 - f) + pts[(i + 1) % k] * f

# levels measured on the reference: low RMS 0.022, >2 kHz RMS 0.0045 (crackles + hiss); the hiss alone is about the
# >2 kHz envelope median between crackles (0.0013)
def rms(v): return np.sqrt(np.mean(v ** 2)) + 1e-12
low *= 0.022 / rms(low)
hiss *= 0.0015 / rms(hiss)
cr *= np.sqrt(max(0.0045 ** 2 - 0.0015 ** 2, 1e-10)) / rms(cr)
x = low + hiss + cr

# --- match the reference's 1/3-octave spectrum (a smooth EQ curve, applied around the circle) ---
try:
    cent, ref = np.load(LTAS)
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(N, 1 / SR)
    P = np.abs(X) ** 2
    mine = np.array([10 * np.log10(P[(fr >= c / 2 ** (1 / 6)) & (fr < c * 2 ** (1 / 6))].mean() + 1e-20) for c in cent])
    gain_db = np.clip(ref - mine, -18, 18)
    gain_db -= np.median(gain_db)                          # shape only; overall level is set below
    g = np.interp(np.log(np.maximum(fr, 1.0)), np.log(cent), gain_db, left=gain_db[0], right=gain_db[-1])
    g += np.where(fr < 250, LOW_DB, LOW_DB * np.clip((400 - fr) / 150, 0, 1))
    x = np.fft.irfft(X * 10 ** (g / 20), N)
except FileNotFoundError:
    print("no ltas file, skipping the EQ match")

x = x / np.max(np.abs(x)) * 0.85
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print("wrote", sys.argv[1], round(D, 1), "s")
