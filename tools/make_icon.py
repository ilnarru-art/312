#!/usr/bin/env python3
"""Иконка 1024x1024: знак радиации (трилистник) на тёмной карте с сеткой и свечением.
Без сторонних библиотек."""
import json
import math
import os
import struct
import sys
import zlib

N = 1024
C = N / 2.0
ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
APP_DIR = "radiation"
OUT_DIR = os.path.join(ROOT, APP_DIR, "Assets.xcassets", "AppIcon.appiconset")

R_IN = 128.0
R_OUT = 330.0
R_HUB = 66.0
HALF = math.pi / 6.0
CENTERS = [-math.pi / 2.0, -math.pi / 2.0 + 2.0 * math.pi / 3.0, -math.pi / 2.0 + 4.0 * math.pi / 3.0]


def mix(a, b, t):
    return a + (b - a) * t


def cover(d):
    v = 0.5 - d
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def trefoil_dist(dx, dy):
    r = math.hypot(dx, dy)
    th = math.atan2(dy, dx)
    d_r = max(R_IN - r, r - R_OUT)
    best = 1e9
    for a in CENTERS:
        delta = (th - a + math.pi) % (2.0 * math.pi) - math.pi
        d_a = (abs(delta) - HALF) * max(r, 1.0)
        best = min(best, max(d_r, d_a))
    return min(best, r - R_HUB)


def pixel(x, y):
    px, py = x + 0.5, y + 0.5
    dx, dy = px - C, py - C
    r = math.hypot(dx, dy)

    t = (px * 0.4 + py * 0.6) / N
    base = [mix(6, 12, t), mix(16, 62, t), mix(36, 84, t)]

    gx = abs((px % 128.0) - 64.0)
    gy = abs((py % 128.0) - 64.0)
    line = min(gx, gy)
    g = cover(64.0 - line - 1.0)
    base = [base[k] + (150 - base[k]) * g * 0.07 for k in range(3)]

    glow = 0.30 * math.exp(-((r / 330.0) ** 2))
    base = [base[0] + (255 - base[0]) * glow, base[1] + (190 - base[1]) * glow, base[2] + (30 - base[2]) * glow]

    ring = cover(abs(r - 420.0) - 7.0)
    if ring > 0:
        base = [base[0] + (255 - base[0]) * ring * 0.45, base[1] + (200 - base[1]) * ring * 0.45, base[2] + (40 - base[2]) * ring * 0.45]

    d = trefoil_dist(dx, dy)
    sh = 0.35 * math.exp(-((max(d, 0.0) / 30.0) ** 2))
    base = [base[k] * (1.0 - sh * 0.5) for k in range(3)]
    c = cover(d)
    if c > 0:
        ty = (py - (C - R_OUT)) / (2.0 * R_OUT)
        ty = 0.0 if ty < 0 else (1.0 if ty > 1 else ty)
        col = [255.0, mix(226, 150, ty), mix(40, 10, ty)]
        base = [base[k] + (col[k] - base[k]) * c for k in range(3)]

    vignette = 1.0 - 0.28 * ((r / 724.0) ** 2)
    return (
        int(min(255, max(0, base[0] * vignette + 0.5))),
        int(min(255, max(0, base[1] * vignette + 0.5))),
        int(min(255, max(0, base[2] * vignette + 0.5))),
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
    with open(os.path.join(ROOT, APP_DIR, "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("Icon written to", OUT_DIR)


if __name__ == "__main__":
    main()
