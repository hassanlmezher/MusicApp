#!/usr/bin/env python3
"""Generate the MusicApp "Verse" mark and app icons as SVG.

The mark is a rounded play triangle cut into five horizontal strips: the lines
of a synced lyric sheet that, together, form Play. The middle strip is the
"now playing" line and is the brightest; the others fade out, as in the app's
lyrics view.

Run: python3 brand/build_logo.py   (writes SVGs into brand/)
PNG icons are rendered from these SVGs (see brand/README.md).
"""
import math
import os

OUT = os.path.dirname(os.path.abspath(__file__))

# Geometry (256 grid)
N, GAP, RADIUS = 5, 8, 16
LEFT, TOP, BOTTOM = 74, 34, 222
RATIO = math.sqrt(3) / 2   # equilateral: edges sit at exactly 30 degrees

# Colour
ACCENT = "#FA2F62"        # Theme.accent / AccentColor
ACCENT_LIGHT = "#FF5378"
ACCENT_DEEP = "#D9134B"
INK = "#0B0B10"           # Theme.background


def rounded_triangle(points, r, step_deg=3):
    out = []
    n = len(points)
    for i in range(n):
        p0, p1, p2 = points[i - 1], points[i], points[(i + 1) % n]
        v1 = (p0[0] - p1[0], p0[1] - p1[1])
        v2 = (p2[0] - p1[0], p2[1] - p1[1])
        l1, l2 = math.hypot(*v1), math.hypot(*v2)
        u1, u2 = (v1[0] / l1, v1[1] / l1), (v2[0] / l2, v2[1] / l2)
        ang = math.acos(u1[0] * u2[0] + u1[1] * u2[1])
        t = r / math.tan(ang / 2)
        a = (p1[0] + u1[0] * t, p1[1] + u1[1] * t)
        b = (p1[0] + u2[0] * t, p1[1] + u2[1] * t)
        bis = (u1[0] + u2[0], u1[1] + u2[1])
        bl = math.hypot(*bis)
        d = r / math.sin(ang / 2)
        c = (p1[0] + bis[0] / bl * d, p1[1] + bis[1] / bl * d)
        a0 = math.atan2(a[1] - c[1], a[0] - c[0])
        da = math.atan2(b[1] - c[1], b[0] - c[0]) - a0
        da = (da + math.pi) % (2 * math.pi) - math.pi
        k = max(2, int(abs(math.degrees(da)) / step_deg))
        out += [(c[0] + r * math.cos(a0 + da * j / k), c[1] + r * math.sin(a0 + da * j / k))
                for j in range(k + 1)]
    return out


def clip_band(poly, y0, y1):
    def clip(poly, keep, y):
        res = []
        for i, cur in enumerate(poly):
            prev = poly[i - 1]
            hit = (prev[0] + (cur[0] - prev[0]) * (y - prev[1]) / ((cur[1] - prev[1]) or 1e-9), y)
            if keep(cur):
                if not keep(prev):
                    res.append(hit)
                res.append(cur)
            elif keep(prev):
                res.append(hit)
        return res
    return clip(clip(poly, lambda q: q[1] >= y0, y0), lambda q: q[1] <= y1, y1)


def strips():
    height = BOTTOM - TOP
    apex = LEFT + height * RATIO
    tri = rounded_triangle([(LEFT, TOP), (apex, (TOP + BOTTOM) / 2), (LEFT, BOTTOM)], RADIUS)
    band = (height - (N - 1) * GAP) / N
    out = []
    for i in range(N):
        y0 = TOP + i * (band + GAP)
        poly = clip_band(tri, y0, y0 + band)
        out.append("M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in poly) + "Z")
    return out


# Optical centre of the mark: between the triangle's centroid and its box centre.
_W = (BOTTOM - TOP) * RATIO
OPTICAL_X = (2 * (LEFT + _W / 3) + (LEFT + _W / 2)) / 3
OPTICAL_Y = (TOP + BOTTOM) / 2


def svg(body, defs=""):
    d = f"<defs>{defs}</defs>" if defs else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">'
            f'<title>MusicApp logo</title>{d}{body}</svg>\n')


def mark(fills, opacities=None, scale=0.84):
    opacities = opacities or [1] * N
    parts = []
    for d, f, o in zip(strips(), fills, opacities):
        op = f' fill-opacity="{o}"' if o != 1 else ""
        parts.append(f'<path d="{d}" fill="{f}"{op}/>')
    g = "".join(parts)
    if scale is not None:
        g = (f'<g transform="translate(128 128) scale({scale}) '
             f'translate({-OPTICAL_X:.2f} {-OPTICAL_Y:.2f})">{g}</g>')
    return g


def write(name, content):
    with open(os.path.join(OUT, name), "w") as f:
        f.write(content)
    print("wrote", name)


FADE = [0.42, 0.72, 1, 0.72, 0.42]
ICON_SCALE = 0.78

if __name__ == "__main__":
    write("logo-symbol-black.svg", svg(mark(["#000"] * N)))
    write("logo-symbol-white.svg", svg(mark(["#FFF"] * N)))
    write("logo-symbol-accent.svg", svg(mark([ACCENT] * N)))
    write("logo-symbol-color.svg", svg(mark([ACCENT] * N, FADE)))

    tile_grad = ('<linearGradient id="t" x1="0" y1="0" x2="0.35" y2="1">'
                 f'<stop offset="0" stop-color="{ACCENT_LIGHT}"/>'
                 f'<stop offset="1" stop-color="{ACCENT_DEEP}"/></linearGradient>')
    write("app-icon.svg", svg('<rect width="256" height="256" fill="url(#t)"/>'
                              + mark(["#FFF"] * N, FADE, ICON_SCALE), tile_grad))

    line_grad = ('<linearGradient id="l" x1="0" y1="0" x2="0" y2="1">'
                 f'<stop offset="0" stop-color="{ACCENT_LIGHT}"/>'
                 f'<stop offset="1" stop-color="{ACCENT}"/></linearGradient>')
    write("app-icon-dark.svg", svg(mark(["url(#l)"] * N, FADE, ICON_SCALE), line_grad))

    write("app-icon-tinted.svg", svg('<rect width="256" height="256" fill="#000"/>'
                                     + mark(["#FFF"] * N, FADE, ICON_SCALE)))
