#!/usr/bin/env python3
"""Builds the skin's textures in Media/ (issue #223): our own, drawn here, nobody else's.

    python3 tools/make_skin.py          (from the repo root: rewrites Media/Skin*.tga)
    python3 tools/make_skin.py check    (exits 1 when a file in Media/ differs from what this draws)

Each is white with an alpha channel, so the game tints it (SetVertexColor, SetGradient), in the
same TGA form as Media/Icon.tga (uncompressed, 32 bits, bottom-left origin), sized in powers of
two as the game needs. Skin.lua cuts each in four corners, four edges and a middle (9-slice), so
the corners stay round at any window size:

  SkinFill  32x32  a rounded square, filled: the panel and card fills
  SkinEdge  32x32  the same square's outline, 2 pixels: the thin line around a panel
  SkinGlow  32x32  a soft halo that fades outward from the corner point: drawn with ADD blend
  SkinDot   16x16  a soft round dot

Every pixel is sampled 4x4 times, so the edges are smooth. Pure Python, no libraries.
"""
import math
import os
import struct
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(REPO, "Media")
SS = 4   # samples per pixel, each way


def sample(n, alpha_at):
    """An n x n image (rows top first) of alpha values 0..255, from alpha_at(x, y) in 0..n"""
    rows = []
    for py in range(n):
        row = []
        for px in range(n):
            total = 0.0
            for sy in range(SS):
                for sx in range(SS):
                    total += alpha_at(px + (sx + 0.5) / SS, py + (sy + 0.5) / SS)
            row.append(max(0, min(255, int(round(255 * total / (SS * SS))))))
        rows.append(row)
    return rows


def rounded_distance(x, y, n, r):
    """Signed distance from (x, y) to the border of an n x n square with corner radius r
    (negative inside)"""
    half = n / 2
    qx, qy = abs(x - half) - (half - r), abs(y - half) - (half - r)
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    return outside + min(max(qx, qy), 0.0) - r


def fill(n):
    r = n / 2
    return sample(n, lambda x, y: 1.0 if rounded_distance(x, y, n, r) <= 0 else 0.0)


def edge(n, width=2.0):
    r = n / 2
    def at(x, y):
        d = rounded_distance(x, y, n, r)
        return 1.0 if -width <= d <= 0 else 0.0
    return sample(n, at)


def glow(n):
    # brightest at the middle point (where the frame's corner sits), fading to nothing at the
    # texture's edge: quick to rise, slow to die
    c = n / 2
    def at(x, y):
        d = math.hypot(x - c, y - c) / c
        return max(0.0, 1.0 - d) ** 2
    return sample(n, at)


def dot(n):
    c = n / 2
    def at(x, y):
        d = math.hypot(x - c, y - c) / c
        return max(0.0, 1.0 - d * d) ** 1.5
    return sample(n, at)


def tga(rows):
    n = len(rows)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, n, n, 32, 8)
    body = bytearray()
    for row in reversed(rows):   # bottom-left origin, like Media/Icon.tga
        for a in row:
            body += bytes((255, 255, 255, a))   # BGRA: white, tinted in game
    return header + bytes(body)


TEXTURES = {
    "SkinFill.tga": lambda: fill(32),
    "SkinEdge.tga": lambda: edge(32),
    "SkinGlow.tga": lambda: glow(32),
    "SkinDot.tga": lambda: dot(16),
}


def main(argv):
    check = argv[:1] == ["check"]
    bad = []
    for name, draw in TEXTURES.items():
        data = tga(draw())
        path = os.path.join(MEDIA, name)
        if check:
            if not os.path.exists(path) or open(path, "rb").read() != data:
                bad.append(name)
        else:
            with open(path, "wb") as f:
                f.write(data)
            print("make_skin: %s (%d bytes)" % (path, len(data)))
    if bad:
        print("make_skin: %s differ from what tools/make_skin.py draws; run python3 tools/make_skin.py"
              % ", ".join(bad), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1:])
