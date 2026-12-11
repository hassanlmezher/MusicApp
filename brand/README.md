# MusicApp brand mark: "Verse"

<img src="app-icon.svg" width="128" alt="MusicApp app icon">

**Idea:** a play button made of lyric lines. A rounded play triangle is cut into five
horizontal strips, the lines of a synced lyric sheet that together form Play. The middle
strip is the "now playing" line and is the brightest; the others fade out, as in the app's
lyrics view.

Why this mark:
- It moves away from the category's clichés (music notes, headphones, vinyl, sound waves
  in a circle) and from the old stock note icon, which looked like Apple Music.
- It shows two things the app does best, play and synced lyrics, in one simple shape.
- It reads at 60 px on the home screen and works in one colour, reversed and tinted.
- The strips can animate: lines sliding in like scrolling lyrics, the bright line moving.

## Files

| File | Use |
| --- | --- |
| `logo-symbol-color.svg` | Main symbol: accent with faded lines, on light or dark backgrounds |
| `logo-symbol-accent.svg` | One-colour accent |
| `logo-symbol-black.svg` / `logo-symbol-white.svg` | One-colour black / reversed white |
| `app-icon.svg` | iOS icon, default (light) appearance |
| `app-icon-dark.svg` | iOS 18 dark appearance (transparent background) |
| `app-icon-tinted.svg` | iOS 18 tinted appearance (greyscale on black) |
| `concepts/` | Exploration: `a-verse-v1` (first build), `a-verse-v2-sliced` (chosen), `b-twin`, `c-breakout` (dropped) |

All files come from `build_logo.py`. Change geometry or colour there, never by hand.

## Construction

- 256 grid. Equilateral play triangle (edges at exactly 30°), height 188, corner radius 16.
- Five equal strips with 8-unit gaps. Odd count, so the apex stays whole on the middle line.
- Fade per line, top to bottom: 42 %, 72 %, 100 %, 72 %, 42 %.
- Centred optically: the anchor is between the triangle's centroid and its box centre, so it
  does not look pushed left.
- In the app icon the mark is 78 % scale (about 57 % of the tile height).

## Colour

| Name | HEX | RGB | Use |
| --- | --- | --- | --- |
| Accent | `#FA2F62` | 250 47 98 | Brand colour, `Theme.accent`, `AccentColor` |
| Accent light | `#FF5378` | 255 83 120 | Top of the icon gradient |
| Accent deep | `#D9134B` | 217 19 75 | Bottom of the icon gradient |
| Ink | `#0B0B10` | 11 11 16 | Dark backgrounds, `Theme.background` |

## Usage

- Clear space: the height of one strip on every side.
- Minimum size: 20 px digital. Below that the gaps close; use the solid one-colour symbol.
- Keep the five strips, the gaps and the fade order. Do not rotate, outline, add shadows
  or recolour single strips.

## Regenerate the icons

```bash
python3 brand/build_logo.py
```

Then render the three `app-icon*.svg` files at 1024 × 1024 PNG into
`MusicApp/Resources/Assets.xcassets/AppIcon.appiconset/` as `AppIcon.png`,
`AppIcon-Dark.png` and `AppIcon-Tinted.png`. The default and tinted PNGs must have no
alpha channel; the dark one keeps a transparent background.

Trademark clearance has not been checked. Run a trademark and reverse image search before
using the mark commercially.
