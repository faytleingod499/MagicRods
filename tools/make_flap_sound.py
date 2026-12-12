#!/usr/bin/env python3
"""Fire Rod: one fiery wing beat (plays on every downstroke while flying up).
    python3 tools/make_flap_sound.py out.wav [seed=1] [fire=1.0]
The shipped fire_flap_1/2/3.ogg: seeds 1, 2, 3 with fire 1.4, then
    ffmpeg -i flap.wav -ac 1 -c:a libvorbis -q:a 5 source/mods/MagicRods/fire_flap_<n>.ogg
Three slightly different beats are picked at random, so a run of flaps doesn't sound like a machine.

Layers (all synthesized):
  - the beat: a soft, low push of air, like a big wing (a short low thump ~70 Hz plus a dark noise "whump" whose
    band slides down from ~500 to ~150 Hz)
  - the fire: a quick roar of flame right after it (noise 300-3000 Hz, fast flicker), swelling and fading in ~0.3 s
  - a few bright crackles in the roar (the same tiny clicks as the Fire Rod's crackle)"""
import sys, numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
rng = np.random.default_rng(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
FIRE = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
D = 0.5
N = int(D * SR)
t = np.arange(N) / SR

def env(attack, decay, delay=0.0):
    tt = np.maximum(t - delay, 0.0)
    e = np.minimum(1.0, tt / attack) * np.exp(-np.maximum(tt - attack, 0.0) / decay)
    e[t < delay] = 0.0
    return e

# the beat: low thump + a sliding dark whump
f0 = rng.uniform(62, 78)
thump = np.sin(2 * np.pi * np.cumsum(f0 + 30 * np.exp(-t / 0.03)) / SR) * env(0.008, 0.07)
noise = rng.standard_normal(N)
whump = np.zeros(N)
hop = 512
for i in range(0, N, hop):                                    # a band-pass whose center slides down
    c = 150 + 350 * np.exp(-(i / SR) / 0.06)
    sos = signal.butter(2, [c * 0.6 / (SR / 2), c * 1.6 / (SR / 2)], "band", output="sos")
    seg = signal.sosfilt(sos, noise[max(0, i - 2048):i + hop])[-min(hop, N - i):]
    whump[i:i + len(seg)] = seg
whump = whump / (np.max(np.abs(whump)) + 1e-9) * env(0.02, 0.09)

# the fire: a quick roar with flicker
roar = signal.sosfilt(signal.butter(2, [300 / (SR / 2), 3000 / (SR / 2)], "band", output="sos"), rng.standard_normal(N))
flick = signal.sosfilt(signal.butter(2, 18 / (SR / 2), "low", output="sos"), rng.standard_normal(N))
flick = 0.6 + 0.4 * flick / (np.max(np.abs(flick)) + 1e-9)
roar = roar / (np.max(np.abs(roar)) + 1e-9) * flick * env(0.04, 0.12, 0.03)

# a few crackles in the roar
cr = np.zeros(N)
for _ in range(rng.integers(4, 8)):
    at = int(rng.uniform(0.04, 0.3) * SR)
    n = int(0.003 * SR)
    c = rng.standard_normal(n) * np.exp(-np.arange(n) / (rng.uniform(0.0003, 0.0008) * SR)) * rng.uniform(0.3, 1.0)
    cr[at:at + n] += c[:max(0, min(n, N - at))]
cr = signal.sosfilt(signal.butter(2, [1500 / (SR / 2), 12000 / (SR / 2)], "band", output="sos"), cr)
cr = cr / (np.max(np.abs(cr)) + 1e-9)

x = 0.55 * thump + 0.75 * whump + FIRE * (0.55 * roar + 0.3 * cr)
f = int(0.06 * SR)
x[-f:] *= np.linspace(1, 0, f) ** 2
x = signal.sosfilt(signal.butter(2, 35 / (SR / 2), "high", output="sos"), x)
x = x / np.max(np.abs(x)) * 10 ** (-1 / 20)
wavfile.write(sys.argv[1], SR, (x * 32767).astype(np.int16))
print(sys.argv[1], "%.2f s" % D)
