#!/usr/bin/env python3
"""Draws the Caster's Rod art: caster_circle.png (the magic circle) and caster_runes.png (the rune atlas), white on
transparent so the shaders can tint them. The glyphs come from an Ancient Hylian style font that is not part of this repo:
    python3 tools/make_caster_art.py /path/to/Ancient_Hylian_-_English.otf source/mods/MagicRods
"""
import math, random, sys
from PIL import Image, ImageDraw, ImageFont

FONT, OUT = sys.argv[1], sys.argv[2]
TEXT = "Ethers Wolf Park"

W = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)

def face(kind, L):
    """A rudimentary face (a white shape with cut-out features), drawn on a 100 x 100 grid and scaled to L pixels."""
    k = L / 100.0
    big = Image.new("RGBA", (L * 2, L * 2), CLEAR)
    d = ImageDraw.Draw(big)
    def P(pts): return [(x * k * 2, y * k * 2) for x, y in pts]
    def E(cx, cy, rx, ry): return [(cx - rx) * k * 2, (cy - ry) * k * 2, (cx + rx) * k * 2, (cy + ry) * k * 2]
    if kind == "wolf":                      # pointed ears, a narrow muzzle, slanted eyes
        d.polygon(P([(10, 4), (36, 28), (64, 28), (90, 4), (94, 50), (68, 90), (50, 98), (32, 90), (6, 50)]), fill=W)
        d.polygon(P([(24, 50), (44, 56), (42, 62), (24, 56)]), fill=CLEAR)
        d.polygon(P([(76, 50), (56, 56), (58, 62), (76, 56)]), fill=CLEAR)
        d.polygon(P([(42, 80), (58, 80), (50, 92)]), fill=CLEAR)
    elif kind == "raccoon":                 # small pointed ears, a dark mask across the eyes
        d.polygon(P([(8, 34), (14, 4), (42, 22)]), fill=W)
        d.polygon(P([(58, 22), (86, 4), (92, 34)]), fill=W)
        d.ellipse(E(50, 58, 43, 38), fill=W)
        d.polygon(P([(10, 48), (34, 42), (50, 50), (66, 42), (90, 48), (84, 68), (60, 66), (50, 60), (40, 66), (16, 68)]), fill=CLEAR)
        d.ellipse(E(31, 56, 5, 5), fill=W)
        d.ellipse(E(69, 56, 5, 5), fill=W)
        d.ellipse(E(50, 82, 6, 5), fill=CLEAR)
    else:                                   # panda: round ears, dark eye patches
        d.ellipse(E(16, 18, 14, 14), fill=W)
        d.ellipse(E(84, 18, 14, 14), fill=W)
        d.ellipse(E(50, 58, 43, 39), fill=W)
        d.polygon(P([(22, 40), (42, 50), (40, 70), (28, 72), (20, 58)]), fill=CLEAR)
        d.polygon(P([(78, 40), (58, 50), (60, 70), (72, 72), (80, 58)]), fill=CLEAR)
        d.ellipse(E(33, 58, 3.5, 3.5), fill=W)
        d.ellipse(E(67, 58, 3.5, 3.5), fill=W)
        d.ellipse(E(50, 76, 7, 5), fill=CLEAR)
    return big.resize((L, L), Image.LANCZOS)

def circle(size=1024):
    S = size * 2                                   # draw big, shrink for smooth edges
    R = S / 2
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    def ring(r, w):
        d.ellipse([R - r, R - r, R + r, R + r], outline=(255, 255, 255, 255), width=int(w))
    ring(R * 0.965, R * 0.036)                      # outer circle
    ring(R * 0.610, R * 0.028)                      # inner circle
    font = ImageFont.truetype(FONT, int(R * 0.27))
    mid = R * 0.785
    # the text goes once around: a letter takes one slot; after each word comes a gap of two slots holding a face of a friend
    # (wolf = Ether, then raccoon, then panda)
    tokens = []
    words = TEXT.split(" ")
    faces = ["wolf", "raccoon", "panda"]
    for w, f in zip(words, faces):
        for ch in w:
            tokens.append((ch, 1))
        tokens.append((f, 2))
    total = sum(t[1] for t in tokens)
    pos = 0
    for tok, weight in tokens:
        a = (pos + weight / 2.0) / total * 2 * math.pi   # angle from the top, clockwise
        pos += weight
        if weight == 1:
            layer = Image.new("RGBA", (int(R * 0.4), int(R * 0.4)), (0, 0, 0, 0))
            ImageDraw.Draw(layer).text((layer.width / 2, layer.height / 2), tok, font=font, fill=(255, 255, 255, 255), anchor="mm")
        else:
            layer = face(tok, int(R * 0.30))
        layer = layer.rotate(-math.degrees(a), resample=Image.BICUBIC, expand=True)   # the top points away from the middle
        cx = R + math.sin(a) * mid
        cy = R - math.cos(a) * mid
        img.alpha_composite(layer, (int(cx - layer.width / 2), int(cy - layer.height / 2)))
    img = img.resize((size, size), Image.LANCZOS)
    img.save(OUT + "/caster_circle.png")

def runes(cw=64, ch_h=128, n=8):
    """The rune atlas: n x n cells, each cw x ch_h (tall, like the glyphs), one glyph per cell."""
    img = Image.new("RGBA", (cw * n, ch_h * n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    font = ImageFont.truetype(FONT, int(ch_h * 0.84))
    letters = [chr(c) for c in range(65, 91)] + [chr(c) for c in range(97, 123)]
    for i in range(n * n):
        ch = letters[i % len(letters)]
        x, y = (i % n) * cw + cw / 2, (i // n) * ch_h + ch_h / 2
        d.text((x, y), ch, font=font, fill=(255, 255, 255, 255), anchor="mm")
    img.save(OUT + "/caster_runes.png")

circle()
runes()
print("wrote", OUT)
