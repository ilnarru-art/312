#!/usr/bin/env python3
"""Рисует иконку приложения 1024x1024 без сторонних библиотек."""
import colorsys
import json
import math
import os
import struct
import sys
import zlib

N = 1024
C = N / 2.0
ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
OUT_DIR = os.path.join(ROOT, "sum", "Assets.xcassets", "AppIcon.appiconset")

R_OUT = 338.0
R_IN = 208.0
R_WHITE_OUT = 198.0
R_WHITE_IN = 166.0
CORNER = 362.0
BRACKET_LEN = 135.0
BRACKET_HALF = 15.0


def cover(d):
    v = 0.5 - d
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def mix(a, b, t):
    return a + (b - a) * t


def seg_dist(px, py, ax, ay, bx, by):
    abx, aby = bx - ax, by - ay
    t = ((px - ax) * abx + (py - ay) * aby) / (abx * abx + aby * aby)
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return math.hypot(px - (ax + abx * t), py - (ay + aby * t))


def blend(base, color, a):
    return (
        base[0] + (color[0] - base[0]) * a,
        base[1] + (color[1] - base[1]) * a,
        base[2] + (color[2] - base[2]) * a,
    )


def pixel(x, y):
    px, py = x + 0.5, y + 0.5
    dx, dy = px - C, py - C
    r = math.hypot(dx, dy)

    t = (px + py) / (2.0 * N)
    glow = math.exp(-((r / 560.0) ** 2))
    base = (
        mix(36, 8, t) + 62 * glow,
        mix(14, 38, t) + 30 * glow,
        mix(92, 108, t) + 92 * glow,
    )

    rs = math.hypot(dx, dy - 28.0)
    if rs > R_OUT - 70:
        a = 0.6 * math.exp(-(((rs - R_OUT) / 62.0) ** 2))
        base = (base[0] * (1 - a), base[1] * (1 - a), base[2] * (1 - a))

    if 340 < r < 366:
        a = cover(max(r - 360.0, 348.0 - r)) * 0.28
        if a > 0:
            base = blend(base, (255, 255, 255), a)

    cw = cover(max(r - R_OUT, R_IN - r))
    if cw > 0:
        h = (math.atan2(dy, dx) / (2 * math.pi)) % 1.0
        k = (r - R_IN) / (R_OUT - R_IN)
        k = 0.0 if k < 0 else (1.0 if k > 1 else k)
        s = 0.60 + 0.35 * k
        cr, cg, cb = colorsys.hsv_to_rgb(h, s, 1.0)
        base = blend(base, (cr * 255, cg * 255, cb * 255), cw)

    ww = cover(max(r - R_WHITE_OUT, R_WHITE_IN - r))
    if ww > 0:
        base = blend(base, (255, 255, 255), ww)

    cd = cover(r - R_WHITE_IN + 6.0)
    if cd > 0:
        tt = (py - (C - R_WHITE_IN)) / (2 * R_WHITE_IN)
        tt = 0.0 if tt < 0 else (1.0 if tt > 1 else tt)
        col = (mix(255, 255, tt), mix(190, 84, tt), mix(70, 96, tt))
        hl = 0.30 * math.exp(-((((px - C + 62) / 105.0) ** 2) + (((py - C + 78) / 62.0) ** 2)))
        col = (col[0] + (255 - col[0]) * hl, col[1] + (255 - col[1]) * hl, col[2] + (255 - col[2]) * hl)
        base = blend(base, col, cd)

    fx, fy = abs(dx), abs(dy)
    lo = CORNER - BRACKET_LEN - 22
    if fx > lo and fy > lo:
        d1 = seg_dist(fx, fy, CORNER, CORNER, CORNER - BRACKET_LEN, CORNER)
        d2 = seg_dist(fx, fy, CORNER, CORNER, CORNER, CORNER - BRACKET_LEN)
        d = min(d1, d2) - BRACKET_HALF
        a = cover(d) * 0.96
        if a > 0:
            base = blend(base, (255, 255, 255), a)

    return (
        int(min(255, max(0, base[0] + 0.5))),
        int(min(255, max(0, base[1] + 0.5))),
        int(min(255, max(0, base[2] + 0.5))),
    )


def write_png(path, rows):
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rows = []
    for y in range(N):
        line = bytearray(1 + N * 3)
        i = 1
        for x in range(N):
            r, g, b = pixel(x, y)
            line[i] = r
            line[i + 1] = g
            line[i + 2] = b
            i += 3
        rows.append(bytes(line))
    write_png(os.path.join(OUT_DIR, "icon.png"), rows)

    with open(os.path.join(OUT_DIR, "Contents.json"), "w") as f:
        json.dump(
            {
                "images": [
                    {"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
                ],
                "info": {"author": "xcode", "version": 1},
            },
            f,
            indent=2,
        )
    with open(os.path.join(ROOT, "sum", "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("Icon written to", OUT_DIR)


if __name__ == "__main__":
    main()
