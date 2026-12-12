"""Draws fire_rod.png (64x64): a dark handle, a red-orange-yellow rod with little flames along it and a warm glow,
in the same pixel style as the other rod icons.  python3 tools/make_fire_icon.py source/mods/MagicRods/fire_rod.png"""
import sys, math, random
from PIL import Image, ImageDraw, ImageFilter

S = 64
random.seed(7)
out = sys.argv[1] if len(sys.argv) > 1 else "fire_rod.png"
base = Image.new("RGBA", (S, S), (0, 0, 0, 0))

a = (12.0, 52.0)            # handle end (bottom left)
b = (50.0, 13.0)            # tip (top right)
def along(t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
def lerp(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(len(c1)))

# soft warm glow behind the rod
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.line([along(0.2), along(1.0)], fill=(255, 110, 20, 150), width=9)
glow = glow.filter(ImageFilter.GaussianBlur(4))
base.alpha_composite(glow)

d = ImageDraw.Draw(base)
deep, mid, hot = (190, 20, 5, 255), (255, 110, 15, 255), (255, 235, 120, 255)
# the rod: drawn in short pieces, colors shifting along it
n = 40
for i in range(n):
    t0, t1 = 0.22 + 0.78 * i / n, 0.22 + 0.78 * (i + 1) / n
    w = 0.5 + 0.5 * math.sin(i * 1.3)
    c = lerp(deep, mid, w) if i % 3 else lerp(mid, hot, w)
    d.line([along(t0), along(t1)], fill=c, width=3)
d.line([along(0.25), along(1.0)], fill=(255, 220, 140, 200), width=1)   # bright core
# the handle
d.line([along(0.0), along(0.24)], fill=(28, 16, 14, 255), width=6)
d.line([along(0.02), along(0.22)], fill=(60, 30, 22, 255), width=2)
# flames rising off the rod
for k in range(9):
    t = 0.3 + 0.7 * random.random()
    x, y = along(t)
    h = random.randint(4, 8)
    for j in range(h):
        f = j / h
        c = lerp(hot, deep, f)
        r = max(0.5, 1.6 * (1 - f))
        cx = x + math.sin(j * 0.9 + k) * 0.8
        cy = y - 2 - j
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(c[0], c[1], c[2], int(230 * (1 - f * 0.6))))
# a flare at the tip
x, y = b
for r, c in [(4, (255, 120, 20, 120)), (2.5, (255, 190, 60, 220)), (1.2, (255, 250, 200, 255))]:
    d.ellipse([x - r, y - r, x + r, y + r], fill=c)
base.save(out)
