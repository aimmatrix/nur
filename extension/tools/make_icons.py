#!/usr/bin/env python3
"""Draws the Nur Shield icons (cat head with a gold crescent on a dark tile) into ../icons.
Needs Pillow (pip install pillow). Run: python3 extension/tools/make_icons.py"""
from pathlib import Path
from PIL import Image, ImageDraw

BG, CREAM, INK, GOLD, PINK = (14, 13, 18, 255), (247, 240, 227, 255), (42, 35, 32, 255), (242, 182, 64, 255), (232, 183, 168, 255)
OUT = Path(__file__).resolve().parent.parent / "icons"

def draw(size: int) -> Image.Image:
    s = 8  # supersample
    W = size * s
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = W / 64.0
    P = lambda pts: [(x * u, y * u) for x, y in pts]
    d.rounded_rectangle([0, 0, W - 1, W - 1], radius=14 * u, fill=BG)
    # head: ears + rounded face
    outline = max(1, round(3.2 * u)) if size >= 32 else max(1, round(4.2 * u))
    ears = [P([(11, 30), (13, 7), (27, 19)]), P([(53, 30), (51, 7), (37, 19)])]
    for e in ears:
        d.polygon(e, fill=CREAM, outline=INK)
        d.line(e + [e[0]], fill=INK, width=outline, joint="curve")
    d.ellipse([9 * u, 16 * u, 55 * u, 58 * u], fill=CREAM, outline=INK, width=outline)
    if size >= 32:
        d.polygon(P([(16, 13), (18, 23), (23, 19)]), fill=PINK)
        d.polygon(P([(48, 13), (46, 23), (41, 19)]), fill=PINK)
    # gold crescent on the forehead
    d.ellipse([27 * u, 20 * u, 37 * u, 30 * u], fill=GOLD)
    d.ellipse([30 * u, 19 * u, 39 * u, 28 * u], fill=CREAM)
    # closed happy eyes
    w = max(1, round(2.6 * u))
    d.arc([17 * u, 33 * u, 27 * u, 41 * u], 200, 340, fill=INK, width=w)
    d.arc([37 * u, 33 * u, 47 * u, 41 * u], 200, 340, fill=INK, width=w)
    # nose + mouth
    d.polygon(P([(29.5, 44), (34.5, 44), (32, 47)]), fill=(229, 140, 138, 255))
    if size >= 32:
        d.arc([26 * u, 44 * u, 32 * u, 50 * u], 20, 160, fill=INK, width=max(1, round(1.8 * u)))
        d.arc([32 * u, 44 * u, 38 * u, 50 * u], 20, 160, fill=INK, width=max(1, round(1.8 * u)))
    return img.resize((size, size), Image.LANCZOS)

if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for n in (16, 32, 48, 128):
        draw(n).save(OUT / f"icon{n}.png")
        print("wrote", OUT / f"icon{n}.png")
