#!/usr/bin/env python3
# ABOUTME: Draws the white "M" layer that marks this fork's app icon, as plain geometry so it needs
# ABOUTME: no font. Run it to regenerate AppIcon.icon/Assets/monogram.png after changing the shape.
"""Usage: python3 scripts/make-icon-monogram.py

The icon is a 1024x1024 composition whose large red block spans x and y 0-737. The M is centered in
that block, so it sits on one flat color and clear of the grid lines.
"""
from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 4  # draw at 4x and shrink, for smooth edges

BLOCK_CENTER = 368.5  # the red block runs 0..737
WIDTH, HEIGHT = 440, 400
STEM = 84  # stroke width of the stems; the V's bottom is as wide
V_DEPTH = 0.62 * HEIGHT


def polygons():
    x0 = BLOCK_CENTER - WIDTH / 2
    y0 = BLOCK_CENTER - HEIGHT / 2
    x1 = x0 + WIDTH
    cx = BLOCK_CENTER
    reach = 1.3 * STEM  # how far each diagonal's top edge runs in from its corner
    bottom = y0 + V_DEPTH
    return [
        [(x0, y0), (x0 + STEM, y0), (x0 + STEM, y0 + HEIGHT), (x0, y0 + HEIGHT)],  # left stem
        [(x1 - STEM, y0), (x1, y0), (x1, y0 + HEIGHT), (x1 - STEM, y0 + HEIGHT)],  # right stem
        [(x0, y0), (x0 + reach, y0), (cx + STEM / 2, bottom), (cx - STEM / 2, bottom)],  # left diagonal
        [(x1, y0), (x1 - reach, y0), (cx - STEM / 2, bottom), (cx + STEM / 2, bottom)],  # right diagonal
    ]


def main():
    big = Image.new("L", (SIZE * SCALE, SIZE * SCALE), 0)
    draw = ImageDraw.Draw(big)
    for shape in polygons():
        draw.polygon([(x * SCALE, y * SCALE) for x, y in shape], fill=255)
    mask = big.resize((SIZE, SIZE), Image.LANCZOS)

    image = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    image.putalpha(mask)
    out = Path(__file__).resolve().parent.parent / "AppIcon.icon" / "Assets" / "monogram.png"
    image.save(out)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
