#!/usr/bin/env python3
"""Synthesizes the Ice Rod's ambience (v11: v10 with longer, softer-starting big cracks): a seamless loop of ancient ice cracking, built from measurements of the user's
reference clip (no audio from the clip is used):
  - ~27 cracks per second overall, in short bursts (median 0.25 s, 25-75%: 0.15-0.85 s) with ~0.3-0.7 s between bursts;
    inside a burst cracks come 2-6 ms apart (median gap 5 ms), with a faint crackle continuing between bursts.
  - each crack is a sharp broadband snap fading 20 dB in about 10-30 ms; loudness spread about 15 dB.
  - the bigger cracks carry a short deep thump around 55-80 Hz (40-100 ms).
  - the final tone is matched to the clip's long-term spectrum in 1/3-octave bands (ref_ltas.npy, measured from the clip).
    python3 tools/make_ice_sound.py out.wav [seed] [tools/ice_ref_ltas.npy] [echo] [semitones]
The shipped ice_ambience.ogg: python3 tools/make_ice_sound.py ice.wav 8 tools/ice_ref_ltas.npy 1.0 7, then
    ffmpeg -i ice.wav -ac 1 -c:a libvorbis -q:a 4 source/mods/MagicRods/ice_ambience.ogg
ice_ref_ltas.npy holds 25 numbers (a 1/3-octave average spectrum measured from a reference recording); no audio from
the reference is used or shipped.
"""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
LEN = 30.0
rng = np.random.default_rng(int(sys.argv[2]) if len(sys.argv) > 2 else 8)
LTAS = sys.argv[3] if len(sys.argv) > 3 else "tools/ice_ref_ltas.npy"
N = int(SR * LEN)
PITCH = 2 ** (float(sys.argv[5]) / 12) if len(sys.argv) > 5 else 1.0     # semitones up: tone, thumps and snap length scale together
mix = np.zeros(N)

def put(x, t0, gain=1.0):
    i = int(t0 * SR) % N
    x = x * gain
    first = min(len(x), N - i)
    mix[i:i + first] += x[:first]
    if first < len(x):
        mix[:len(x) - first] += x[first:]

def crack(loud):
    """one snap: instant start, exponential fade (tau 3-12 ms), a slightly different colour every time"""
    tau = float(np.exp(rng.normal(np.log(0.0065 / PITCH), 0.45)))
    n = int(min(0.12, tau * 9) * SR)
    k = np.arange(n)
    x = rng.standard_normal(n) * np.exp(-k / (tau * SR))
    x[:8] *= np.linspace(0.3, 1.0, 8)
    tilt = rng.uniform(-0.6, 0.6)                    # brighter or darker snap
    if tilt > 0:
        x = x + tilt * np.diff(x, prepend=0) * 3
    else:
        x = signal.lfilter([1 + tilt], [1, tilt], x)
    return x * loud

def thump(loud, soft=False):
    """the deep body of a big crack: 55-80 Hz, 40-100 ms (soft: slower start, a bit longer)"""
    f0 = rng.uniform(55, 80) * PITCH
    d = rng.uniform(0.03, 0.07) / PITCH * (1.5 if soft else 1.0)
    n = int(d * 6 * SR)
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f0 * t + rng.uniform(0, 6)) * np.exp(-t / d) * np.minimum(1, t / (0.012 if soft else 0.003)) * loud

def big_crack(loud):
    """v11: the opening crack of a burst, drawn out: a soft 8 ms rise and a tearing run of overlapping snaps over ~80 ms"""
    span = rng.uniform(0.06, 0.10) / PITCH ** 0.5
    n = int((span + 0.15) * SR)
    x = np.zeros(n)
    t = 0.0
    k = 0
    while t < span:
        c = crack(float(np.exp(rng.normal(0, 0.3))) * (1.0 - 0.6 * t / span))
        i = int(t * SR)
        m = min(len(c), n - i)
        x[i:i + m] += c[:m]
        t += rng.uniform(0.006, 0.016)
        k += 1
    tau = 0.028 / PITCH ** 0.5
    body = signal.sosfilt(signal.butter(2, [600 * PITCH / (SR / 2), 6000 / (SR / 2)], "band", output="sos"), rng.standard_normal(n))
    body *= np.exp(-np.arange(n) / (tau * SR)) * 0.6
    x = x + body
    rise = int(0.008 * SR)
    x[:rise] *= np.linspace(0.0, 1.0, rise) ** 1.5
    return x * loud / max(1.0, k ** 0.5) * 1.6

def burst(t0, length):
    """v10: a big crack first, then a few smaller cracks spread out (no rapid shower of little pops)"""
    first = float(np.exp(rng.normal(0.9, 0.35)))
    put(big_crack(first), t0)
    put(thump(first * 0.5, soft=True), t0)
    t = float(np.exp(rng.normal(np.log(0.016), 0.6)))
    while t < length:
        fade = 0.25 + 0.75 * np.exp(-t / (0.4 * length + 0.05))       # followers die down after the big crack
        loud = float(np.exp(rng.normal(-0.35, 0.6))) * fade
        put(crack(loud), t0 + t)
        if loud > 1.6:
            put(thump(loud * 0.5), t0 + t)
        t += float(np.exp(rng.normal(np.log(0.016), 0.7)))
        if rng.random() < 0.3:
            t += float(np.exp(rng.normal(np.log(0.05), 0.7)))      # longer hesitations

# bursts around the loop
t = rng.uniform(0.1, 0.5)
while t < LEN - 0.3:
    length = float(np.clip(rng.lognormal(np.log(0.32), 1.05), 0.06, 3.0))
    length = min(length, LEN - 0.2 - t)
    burst(t, length)
    t += length + float(np.clip(rng.lognormal(np.log(0.55), 0.5), 0.2, 1.8))

# the faint crackle that never quite stops
t = 0.0
while t < LEN:
    put(crack(float(np.exp(rng.normal(np.log(0.14), 0.5)))), t)
    t += rng.exponential(0.07)

# match the clip's long-term spectrum (1/3-octave bands): circular, so the loop stays seamless
centers, ref = np.load(LTAS)
centers = centers * PITCH          # the reference's tone curve, moved up
f, P = signal.welch(mix, SR, nperseg=4096)
mine = []
for c in centers:
    lo, hi = c / 2 ** (1 / 6), c * 2 ** (1 / 6)
    m = (f >= lo) & (f < hi)
    mine.append(10 * np.log10(P[m].mean() + 1e-20))
gain_db = (ref - ref.max()) - (np.array(mine) - max(mine))
F = np.fft.rfftfreq(N, 1 / SR)
g = np.interp(np.log(np.maximum(F, 1)), np.log(centers), gain_db, left=gain_db[0], right=gain_db[-1])
g[F < 35] = -60
spec = np.fft.rfft(mix) * 10 ** (g / 20)
mix = np.fft.irfft(spec, N)

# a slight echo (v9): two soft, darker repeats and a short dark tail, all circular so the loop stays seamless
def dark(x, f):
    return signal.sosfiltfilt(signal.butter(2, f / (SR / 2), "low", output="sos"), x)
ECHO = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
wet = 0.32 * np.roll(dark(mix, 3500), int(0.12 * SR)) + 0.18 * np.roll(dark(mix, 2200), int(0.26 * SR))
ir_n = int(0.9 * SR)
ir = rng.standard_normal(ir_n) * np.exp(-np.arange(ir_n) / (0.22 * SR))
ir[:int(0.02 * SR)] = 0
ir = dark(ir, 2500)
ir /= np.sqrt((ir ** 2).sum())
wet += 0.35 * np.fft.irfft(np.fft.rfft(mix) * np.fft.rfft(ir, N), N)
mix = mix + ECHO * wet

rms = np.sqrt((mix ** 2).mean())
mix = mix / rms * 10 ** (-34 / 20)
mix = np.tanh(mix / 0.6) * 0.6
wavfile.write(sys.argv[1], SR, (np.clip(mix, -1, 1) * 32767).astype(np.int16))
print("peak dB %.1f  rms dB %.1f" % (20 * np.log10(np.abs(mix).max()), 20 * np.log10(np.sqrt((mix ** 2).mean()))))
