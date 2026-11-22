#!/usr/bin/env python3
# KielMail - generate the small dots for the storage display
# (DESIGN.md, section 18). Each image is 12 x 16 pixels: a dot of 8 pixels
# and 4 transparent pixels on the right as space before the account name.
# Usage: python3 tools/quota-punkte-erzeugen.py images
# Needs: Pillow
import os, sys
from PIL import Image, ImageDraw

out = sys.argv[1]

# name : (colour light, colour dark); same green, yellow and red as the
# folder icons. None = fully transparent
DOTS = {
    "quota-green":  ("#2E7D4F", "#7CC79A"),
    "quota-yellow": ("#B07A12", "#E8C060"),
    "quota-red":    ("#B03A3A", "#EC8A8A"),
    "quota-none":   (None, None),
}

def dot(colour, target, w=12, h=16, size=8, f=4):
    # Drawn 4x larger and scaled down, so that the edge is smooth
    im = Image.new("RGBA", (w * f, h * f), (0, 0, 0, 0))
    if colour:
        top = (h - size) // 2 * f
        ImageDraw.Draw(im).ellipse([0, top, size * f - 1, top + size * f - 1], fill=colour)
    im.resize((w, h), Image.LANCZOS).save(target)

for name, (light, dark) in DOTS.items():
    dot(light, os.path.join(out, f"{name}-light.png"))
    dot(dark, os.path.join(out, f"{name}-dark.png"))
