# MusicApp brand mark: "Listener"

<img src="app-icon.svg" width="128" alt="MusicApp app icon">

**Idea:** a stickman wearing headphones, the simplest possible person lost in their music.
White on black, one stroke weight, nothing else.

- The stick figure is friendly and personal: the app is about *your* music, offline, with you.
- Black and white only, so it matches the app's dark theme and works in any one-colour use.
- The head and headphones carry the idea on their own, so the head-only version is the app
  icon; the full figure is for larger uses.

## Files

| File | Use |
| --- | --- |
| `app-icon.svg` | iOS app icon: head and headphones, black on white |
| `app-icon-dark.svg` / `app-icon-tinted.svg` | iOS 18 dark and tinted appearances: same head, white on black |
| `logo-white-on-black.svg` | Full stickman figure, dark theme |
| `logo-black-on-white.svg` | Full stickman figure, light theme |
| `logo-head-white-on-black.svg` | Head and headphones only, dark theme |
| `logo-head-black-on-white.svg` | Head and headphones only, light theme |
| `concepts/` | Stickman drafts (`stickman-v1`…`v4`; v3 chosen) and the earlier "Verse" direction in `concepts/verse/` |

All files come from `build_logo.py`. Change geometry there, never by hand.

## Construction

- 256 grid, one stroke weight of 16 for head, headband, neck and arms, round caps and joins.
- Head: circle, radius 54, centre (128, 114).
- Headband: half-ellipse 72 × 80 over the head; its ends run into the ear cups.
- Ear cups: solid 32 × 58 rounded rectangles (radius 14), with a 10-unit gap drawn in the
  background colour so they sit cleanly over the head outline.
- Body: neck straight down, arms drop at exactly 45° from the shoulder point; neck and arms
  run off the bottom edge of the tile.

## Colour

| Name | HEX | RGB |
| --- | --- | --- |
| Black | `#000000` | 0 0 0 |
| White | `#FFFFFF` | 255 255 255 |

Only these two. The ear-cup gap must always be the background colour, so the SVGs are made
for a solid background. For a transparent version, convert the strokes to outlines and cut the
gaps out in a vector editor.

## Usage

- Clear space: the width of one ear cup on every side of the head-only mark.
- Minimum size: 24 px for the full figure, 16 px for the head-only mark.
- Do not add colour, outlines or shadows, change the stroke weight, or draw a face.

## Regenerate the icons

```bash
python3 brand/build_logo.py
```

Then render the three `app-icon*.svg` files at 1024 × 1024 PNG with no alpha channel into
`MusicApp/Resources/Assets.xcassets/AppIcon.appiconset/` as `AppIcon.png`,
`AppIcon-Dark.png` and `AppIcon-Tinted.png`.

Trademark clearance has not been checked. Headphone figures are common: run a trademark and
reverse image search before using the mark commercially.
