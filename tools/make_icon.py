#!/usr/bin/env python3
"""Иконка 1024x1024: музыкальная нота в расходящихся кольцах на закатном градиенте.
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
OUT_DIR = os.path.join(ROOT, "sum", "Assets.xcassets", "AppIcon.appiconset")

STOPS = [
    (0.00, (255, 150, 55)),
    (0.50, (238, 55, 135)),
    (1.00, (105, 60, 235)),
]
RINGS = [(325, 0.34), (405, 0.22), (485, 0.13)]
COS_A = math.cos(-0.38)
SIN_A = math.sin(-0.38)


def mix(a, b, t):
    return a + (b - a) * t


def grad(t):
    t = 0.0 if t < 0 else (1.0 if t > 1 else t)
    for k in range(len(STOPS) - 1):
        t0, c0 = STOPS[k]
        t1, c1 = STOPS[k + 1]
        if t <= t1:
            u = (t - t0) / (t1 - t0)
            return [mix(c0[i], c1[i], u) for i in range(3)]
    return list(STOPS[-1][1])


def cover(d):
    v = 0.5 - d
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def seg_dist(px, py, ax, ay, bx, by):
    abx, aby = bx - ax, by - ay
    denom = abx * abx + aby * aby
    t = ((px - ax) * abx + (py - ay) * aby) / denom
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return math.hypot(px - (ax + abx * t), py - (ay + aby * t))


def note_dist(x, y):
    hx, hy, rx, ry = -45.0, 95.0, 88.0, 64.0
    u = (x - hx) * COS_A - (y - hy) * SIN_A
    v = (x - hx) * SIN_A + (y - hy) * COS_A
    head = (math.hypot(u / rx, v / ry) - 1.0) * ry
    stem = seg_dist(x, y, 37.0, 85.0, 37.0, -175.0) - 15.0
    f1 = seg_dist(x, y, 37.0, -175.0, 108.0, -118.0) - 15.0
    f2 = seg_dist(x, y, 108.0, -118.0, 128.0, -48.0) - 15.0
    return min(head, stem, f1, f2)


def pixel(x, y):
    px, py = x + 0.5, y + 0.5
    dx, dy = px - C, py - C
    r = math.hypot(dx, dy)

    base = grad((px + py) / (2.0 * N))
    glow = 0.22 * math.exp(-((r / 360.0) ** 2))
    base = [base[k] + (255 - base[k]) * glow for k in range(3)]

    for radius, alpha in RINGS:
        d = abs(r - radius) - 11.0
        c = cover(d)
        if c > 0:
            base = [base[k] + (255 - base[k]) * c * alpha for k in range(3)]

    if r < 275:
        c = cover(r - 262.0)
        base = [base[k] + (255 - base[k]) * c * 0.17 for k in range(3)]
    ce = cover(abs(r - 262.0) - 3.0)
    if ce > 0:
        base = [base[k] + (255 - base[k]) * ce * 0.5 for k in range(3)]

    ds = note_dist(dx + 5 - 12, dy - 15 - 18)
    sh = 0.38 * math.exp(-((max(ds, 0.0) / 24.0) ** 2))
    base = [base[k] * (1.0 - sh) for k in range(3)]

    dn = note_dist(dx + 5, dy - 15)
    cn = cover(dn)
    if cn > 0:
        shade = 1.0 - 0.06 * ((dy + 190.0) / 380.0)
        base = [base[k] + (255.0 * shade - base[k]) * cn for k in range(3)]

    vignette = 1.0 - 0.22 * ((r / 724.0) ** 2)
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
    with open(os.path.join(ROOT, "sum", "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("Icon written to", OUT_DIR)


if __name__ == "__main__":
    main()
