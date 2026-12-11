#!/usr/bin/env python3
"""Generate the MusicApp "Listener" logo and app icons as SVG.

The mark is a stickman wearing headphones, drawn in one stroke weight:
a round head, a headband, two solid ear cups, and a neck and arms that run
off the bottom of the tile. Black and white only.

Run: python3 brand/build_logo.py   (writes SVGs into brand/)
PNG icons are rendered from these SVGs (see brand/README.md).
"""
import os

OUT = os.path.dirname(os.path.abspath(__file__))

STROKE = 16          # one weight for head, band, neck and arms (256 grid)
KNOCKOUT = 10        # gap drawn around each ear cup so it sits cleanly over the head
HEAD = (128, 114, 54)            # cx, cy, r
BAND = "M56 112 V106 A72 80 0 0 1 200 106 V112"   # ends run into the cups
CUPS = [(40, 88), (184, 88)]     # x, y of each ear cup
CUP_W, CUP_H, CUP_R = 32, 58, 14
NECK_TOP = HEAD[1] + HEAD[2] + STROKE / 2 - 4
SHOULDER_Y = 212
ARM = 50             # arms drop at exactly 45 degrees


def figure(ink, paper, body=True):
    cx, cy, r = HEAD
    parts = [f'<circle cx="{cx}" cy="{cy}" r="{r}"/>']
    if body:
        parts.append(f'<path d="M{cx} {NECK_TOP:g} V268"/>')
        parts.append(f'<path d="M{cx - ARM} {SHOULDER_Y + ARM} L{cx} {SHOULDER_Y} '
                     f'L{cx + ARM} {SHOULDER_Y + ARM}"/>')
    for x, y in CUPS:
        parts.append(f'<rect x="{x}" y="{y}" width="{CUP_W}" height="{CUP_H}" rx="{CUP_R}" '
                     f'fill="{ink}" stroke="{paper}" stroke-width="{KNOCKOUT}" paint-order="stroke"/>')
    parts.append(f'<path d="{BAND}"/>')   # drawn last so it joins the cups cleanly
    g = "".join(parts)
    shift = 0 if body else 22   # head-only version is centred in the tile
    return (f'<g fill="none" stroke="{ink}" stroke-width="{STROKE}" stroke-linecap="round" '
            f'stroke-linejoin="round" transform="translate(0 {shift})">{g}</g>')


def svg(ink, paper, body=True, bg=True):
    rect = f'<rect width="256" height="256" fill="{paper}"/>' if bg else ""
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">'
            f'<title>MusicApp logo</title>{rect}{figure(ink, paper, body)}</svg>\n')


def write(name, content):
    with open(os.path.join(OUT, name), "w") as f:
        f.write(content)
    print("wrote", name)


BLACK, WHITE = "#000000", "#FFFFFF"

if __name__ == "__main__":
    # App icon: head-only mark. Default is black on white; iOS 18 dark and tinted
    # appearances use the reversed white-on-black version.
    write("app-icon.svg", svg(BLACK, WHITE, body=False))
    write("app-icon-dark.svg", svg(WHITE, BLACK, body=False))
    write("app-icon-tinted.svg", svg(WHITE, BLACK, body=False))
    # Full figure and head-only mark, in both themes.
    write("logo-white-on-black.svg", svg(WHITE, BLACK))
    write("logo-black-on-white.svg", svg(BLACK, WHITE))
    write("logo-head-white-on-black.svg", svg(WHITE, BLACK, body=False))
    write("logo-head-black-on-white.svg", svg(BLACK, WHITE, body=False))
