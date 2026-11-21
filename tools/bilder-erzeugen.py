#!/usr/bin/env python3
# KielMail - generate PNG images for the Tk 8.6 GUI (Tk 8.6 cannot load SVG).
# - Coloured Tabler icons (MIT licence) for light and dark mode
# - Images for the light/dark switch
# Usage: python3 tools/bilder-erzeugen.py <tabler-outline-svg-dir> images
# File names: <name>-light.png / <name>-dark.png (DESIGN.md, section 21)
# Needs: rsvg-convert (librsvg), Pillow
import os, subprocess, sys
from PIL import Image, ImageDraw

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)

# name in KielMail : (tabler icon, size, colour light, colour dark)
# Colours: see DESIGN.md, sections 9 and 18
ICONS = {
    "inbox":      ("inbox",            16, "#1F5FA8", "#7FB2E8"),
    "drafts":     ("file-pencil",      16, "#B07A12", "#E8C060"),
    "templates":  ("files",            16, "#B07A12", "#E8C060"),
    "sent":       ("send",             16, "#2E7D4F", "#7CC79A"),
    "archive":    ("archive",          16, "#A0522D", "#E0A070"),
    "year":       ("folder",           16, "#A0522D", "#E0A070"),
    "spam":       ("alert-octagon",    16, "#B03A3A", "#EC8A8A"),
    "trash":      ("trash",            16, "#7A7A7A", "#A0A0A0"),
    "folder":     ("folder",           16, "#7A3E9D", "#C39BE0"),
    # toolbar, drawn in the normal text colour
    "compose":    ("pencil",           18, "#3A3A3A", "#D0D0D0"),
    "search":     ("search",           16, "#6B6B6B", "#9A9A9A"),
    "reply":      ("arrow-back-up",    18, "#3A3A3A", "#D0D0D0"),
    "replyall":   ("arrows-left",      18, "#3A3A3A", "#D0D0D0"),
    "forward":    ("arrow-forward-up", 18, "#3A3A3A", "#D0D0D0"),
    "tb-archive": ("archive",          18, "#3A3A3A", "#D0D0D0"),
    "tb-trash":   ("trash",            18, "#3A3A3A", "#D0D0D0"),
    "more":       ("dots",             18, "#3A3A3A", "#D0D0D0"),
    "sun":        ("sun",              16, "#6B6B6B", "#9A9A9A"),
    "moon":       ("moon",             16, "#6B6B6B", "#9A9A9A"),
    # list of conversations (DESIGN.md, section 17): star yellow, the others
    # grey like the date. "../filled/star": the filled star of Tabler
    "star":       ("../filled/star",   14, "#B07A12", "#E8C060"),
    "attach":     ("paperclip",        14, "#6B6B6B", "#9A9A9A"),
    "signed":     ("signature",        14, "#6B6B6B", "#9A9A9A"),
    "encrypted":  ("lock",             14, "#6B6B6B", "#9A9A9A"),
}

def render_icon(svgname, size, colour, target):
    svg = open(os.path.join(src, svgname + ".svg"), encoding="utf-8").read()
    svg = svg.replace("currentColor", colour)
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", target],
                   input=svg.encode("utf-8"), check=True)

# Folder icons of the left column: 4 transparent pixels on the right as
# space before the name (ttk::treeview in Tk 8.6 has no option for it)
FOLDER_ICONS = {"inbox", "drafts", "templates", "sent", "archive", "year", "spam", "trash", "folder"}
# Icons of the list stand side by side: 4 pixels of space on the left
LIST_ICONS = {"star", "attach", "signed", "encrypted"}

def pad_right(target, pixels=4):
    im = Image.open(target).convert("RGBA")
    padded = Image.new("RGBA", (im.width + pixels, im.height), (0, 0, 0, 0))
    padded.paste(im, (0, 0))
    padded.save(target)

def pad_left(target, pixels=4):
    im = Image.open(target).convert("RGBA")
    padded = Image.new("RGBA", (im.width + pixels, im.height), (0, 0, 0, 0))
    padded.paste(im, (pixels, 0))
    padded.save(target)

for name, (svgname, size, light, dark) in ICONS.items():
    for colour, mode in ((light, "light"), (dark, "dark")):
        target = os.path.join(out, f"{name}-{mode}.png")
        render_icon(svgname, size, colour, target)
        if name in FOLDER_ICONS:
            pad_right(target)
        if name in LIST_ICONS:
            pad_left(target)

# --- switch images: 36 x 20 pixels, drawn 4x larger and scaled down -------
def switch(track, knob, on, target, w=36, h=20, f=4):
    im = Image.new("RGBA", (w * f, h * f), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, w * f - 1, h * f - 1], radius=h * f // 2, fill=track)
    m = 2 * f                                   # margin around the knob
    k = h * f - 2 * m                           # knob diameter
    x = (w * f - m - k) if on else m
    d.ellipse([x, m, x + k, m + k], fill=knob)
    im.resize((w, h), Image.LANCZOS).save(target)

# light mode: grey track = off (light), blue track = on (dark)
switch("#C9C5BB", "#FFFFFF", False, os.path.join(out, "switch-off-light.png"))
switch("#1F5FA8", "#FFFFFF", True,  os.path.join(out, "switch-on-light.png"))
# dark mode
switch("#5A5A5A", "#E4E4E4", False, os.path.join(out, "switch-off-dark.png"))
switch("#7FB2E8", "#242424", True,  os.path.join(out, "switch-on-dark.png"))
print("ok:", len(os.listdir(out)), "files in", out)
