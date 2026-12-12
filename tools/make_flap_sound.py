#!/usr/bin/env python3
"""Fire Rod: one wing beat while flying up: a deep, billowing whoomp of air, like a large dragon's wing.
Modeled on numbers measured from a dragon wing recording the user picked (nothing from it is used: only the timing,
envelope and its 1/3-octave spectrum in tools/flap_ref_ltas.npy).
    python3 tools/make_flap_sound.py out.wav [seed=1] [ltas=tools/flap_ref_ltas.npy] [fire=0.0]
The shipped fire_flap_1/2/3.ogg: seeds 1, 2, 3 with the defaults, then
    ffmpeg -i flap.wav -ac 1 -c:a libvorbis -q:a 5 source/mods/MagicRods/fire_flap_<n>.ogg

Measured from the reference (8 flaps, one every 1.01 s):
  - each flap builds for ~0.17 s with two small swells on the way up (at -0.12 s and -0.05 s: 0.2 and 0.4 of the peak),
    peaks, and falls off fast (~0.07 s to 10%), leaving a faint tail (~3-4% for ~0.3 s)
  - it is very deep: ~70% of the energy (above 30 Hz) is in 30-80 Hz, the rest mostly 80-300 Hz; median ~51 Hz
  - brighter air (centroid ~170-210 Hz) on the way up and in the tail, the deepest push right at the peak (~55 Hz)
The beat is laid out with its peak at 0.22 s; the whole sound is 0.8 s."""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
rng = np.random.default_rng(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
LTAS = sys.argv[3] if len(sys.argv) > 3 else "tools/flap_ref_ltas.npy"
FIRE = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
D = 0.8
N = int(D * SR)
t = np.arange(N) / SR
PEAK = 0.22 + rng.uniform(-0.01, 0.01)

def bump(center, width):
    return np.exp(-((t - center) / width) ** 2)

# loudness over the flap: two small swells on the way up, a big peak, a fast fall and a faint tail
up = np.clip((t - (PEAK - 0.22)) / 0.22, 0, 1) ** 1.6
rise = up * np.where(t <= PEAK, 1.0, 0.0)
fall = np.exp(-np.maximum(t - PEAK, 0) / 0.016) * np.where(t > PEAK, 1.0, 0.0)
tail = 0.04 * np.exp(-np.maximum(t - PEAK - 0.06, 0) / 0.25) * np.clip((t - PEAK) / 0.06, 0, 1)
env = np.maximum(rise, fall) + tail
env = np.maximum(env, 0.2 * bump(PEAK - 0.12, 0.018) + 0.41 * bump(PEAK - 0.05, 0.02))

# the push: deep noise (mostly 30-80 Hz) - strongest right at the peak
deep = signal.sosfilt(signal.butter(3, [28 / (SR / 2), 95 / (SR / 2)], "band", output="sos"), rng.standard_normal(N + 8192))[8192:]
deep /= np.max(np.abs(deep)) + 1e-9
# the air: a brighter rush (80-450 Hz), more on the way up and in the tail than at the peak itself
air = signal.sosfilt(signal.butter(2, [80 / (SR / 2), 450 / (SR / 2)], "band", output="sos"), rng.standard_normal(N + 8192))[8192:]
air /= np.max(np.abs(air)) + 1e-9
air_mix = 0.35 + 0.45 * (1 - bump(PEAK, 0.03))
x = env * (deep + air_mix * air)
if FIRE > 0:
    fl = signal.sosfilt(signal.butter(2, [400 / (SR / 2), 2500 / (SR / 2)], "band", output="sos"), rng.standard_normal(N))
    x += FIRE * 0.2 * fl / (np.max(np.abs(fl)) + 1e-9) * bump(PEAK + 0.1, 0.08)

# match the reference's spectrum (above 30 Hz), as a smooth EQ curve
try:
    cent, ref = np.load(LTAS)
    X = np.fft.rfft(x)
    fr = np.fft.rfftfreq(N, 1 / SR)
    P = np.abs(X) ** 2
    mine = np.array([10 * np.log10(P[(fr >= c / 2 ** (1 / 6)) & (fr < c * 2 ** (1 / 6))].mean() + 1e-20) for c in cent])
    use = (cent >= 31) & (cent <= 8000)
    gain = np.clip(ref - mine, -24, 24)
    gain -= np.median(gain[use])
    gain[cent < 31] = gain[use][0]
    gain[cent > 8000] = gain[use][-1]
    g = np.interp(np.log(np.maximum(fr, 1.0)), np.log(cent), gain)
    x = np.fft.irfft(X * 10 ** (g / 20), N)
except FileNotFoundError:
    print("no ltas file, skipping the EQ match")

x = signal.sosfilt(signal.butter(2, 25 / (SR / 2), "high", output="sos"), x)
f = int(0.05 * SR)
x[:int(0.005 * SR)] *= np.linspace(0, 1, int(0.005 * SR))
x[-f:] *= np.linspace(1, 0, f) ** 2
x = x / np.max(np.abs(x)) * 10 ** (-1 / 20)
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print(sys.argv[1], "%.2f s" % D)
