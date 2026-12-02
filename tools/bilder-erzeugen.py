#!/usr/bin/env python3
# KielMail - generate PNG images for the Tk 8.6 GUI (Tk 8.6 cannot load SVG).
# - Coloured Tabler icons (MIT licence) for light and dark mode
# - Images for the light/dark switch
# - Tray icons (envelope, with and without dot)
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
    "trash":      ("trash",            16, "#747A80", "#A3A7AB"),
    "folder":     ("folder",           16, "#7A3E9D", "#C39BE0"),
    # toolbar, drawn in a slightly softer text colour
    "compose":    ("pencil",           18, "#343A40", "#CFD2D5"),
    "search":     ("search",           16, "#6E7378", "#9C9EA0"),
    "reply":      ("arrow-back-up",    18, "#343A40", "#CFD2D5"),
    "replyall":   ("arrows-left",      18, "#343A40", "#CFD2D5"),
    "forward":    ("arrow-forward-up", 18, "#343A40", "#CFD2D5"),
    "tb-archive": ("archive",          18, "#343A40", "#CFD2D5"),
    "tb-trash":   ("trash",            18, "#343A40", "#CFD2D5"),
    "more":       ("dots",             18, "#343A40", "#CFD2D5"),
    "sun":        ("sun",              16, "#6E7378", "#9C9EA0"),
    "moon":       ("moon",             16, "#6E7378", "#9C9EA0"),
    # list of conversations (DESIGN.md, section 17): star yellow, the others
    # grey like the date. "../filled/star": the filled star of Tabler
    "star":       ("../filled/star",   14, "#B07A12", "#E8C060"),
    "attach":     ("paperclip",        14, "#6E7378", "#9C9EA0"),
    "signed":     ("signature",        14, "#6E7378", "#9C9EA0"),
    "encrypted":  ("lock",             14, "#6E7378", "#9C9EA0"),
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

# Colours from the palette (DESIGN.md, section 19); the switch sits on
# the toolbar (colour panel), so the "off" track is one step darker.
# light mode: grey track = off (light), blue track = on (dark)
switch("#A9B0B7", "#FFFFFF", False, os.path.join(out, "switch-off-light.png"))
switch("#1F5FA8", "#FFFFFF", True,  os.path.join(out, "switch-on-light.png"))
# dark mode: knob of the "on" switch in the window colour bg
switch("#4A5058", "#DCDDDC", False, os.path.join(out, "switch-off-dark.png"))
switch("#6FA7DC", "#2C3035", True,  os.path.join(out, "switch-on-dark.png"))
# --- tray icons (DESIGN.md, section 22): 22 x 22 pixels, only one version ---
# Drawn pixel by pixel, WITHOUT smoothing: the tray of XFCE (via tktray)
# cannot show half transparent pixels and draws them as white and black
# seams. So every pixel is either fully visible or fully transparent.
# The envelope is always light with a dark outline: KielMail does not
# know the colour of the panel, the outline makes it visible on any panel.
# tray-new.png has a dot in the accent colour at the bottom right.
TRAY_LINE = "#1E2124"     # outline and flap (text colour of the light palette)
TRAY_FILL = "#F2F3F4"     # light envelope
TRAY_DOT  = "#6FA7DC"     # accent colour of the dark palette

def tray(target, dot=False):
    im = Image.new("RGBA", (22, 22), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)                       # draws without smoothing
    top, bottom = 3, 18                          # envelope 22 x 16 pixels
    d.rectangle([0, top, 21, bottom], fill=TRAY_FILL, outline=TRAY_LINE)
    # cut off the four corner pixels: looks slightly rounded
    for x, y in ((0, top), (21, top), (0, bottom), (21, bottom)):
        im.putpixel((x, y), (0, 0, 0, 0))
    # the flap: two lines from the upper corners to the middle
    d.line([(1, top + 1), (10, top + 8)], fill=TRAY_LINE)
    d.line([(20, top + 1), (11, top + 8)], fill=TRAY_LINE)
    if dot:
        d.ellipse([12, 12, 21, 21], fill=TRAY_DOT, outline=TRAY_LINE)
    im.save(target)

tray(os.path.join(out, "tray.png"))
tray(os.path.join(out, "tray-new.png"), dot=True)

print("ok:", len(os.listdir(out)), "files in", out)
