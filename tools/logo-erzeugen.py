#!/usr/bin/env python3
# Erzeugt das KielMail-Logo (Windjammer) in zwei Farbvarianten.
# Bewusst einfaches SVG ohne CSS, Verläufe oder Masken, damit es auch
# der eingebaute SVG-Renderer von Tk (nanosvg) sauber darstellt.
import sys

# Aufruf: python3 tools/logo-erzeugen.py tools
# Danach die PNGs fuer images/ erzeugen, z. B.:
#   rsvg-convert -h 28 -o images/kielmail-logo-28-light.png tools/kielmail-logo-light.svg
#   rsvg-convert -h 64 -o images/kielmail-logo-64-light.png tools/kielmail-logo-light.svg
# (ebenso fuer -dark)

def segel(cx, y0, y1, wo, wu, bauch=2.0):
    """Rahsegel: oben wo breit, unten wu breit, Unterkante leicht gewölbt."""
    return (f"M{cx-wo/2:.1f},{y0:.1f} L{cx+wo/2:.1f},{y0:.1f} "
            f"L{cx+wu/2:.1f},{y1:.1f} Q{cx:.1f},{y1+bauch:.1f} {cx-wu/2:.1f},{y1:.1f} Z")

def schiff(farbe):
    teile = []
    # Rumpf: Bug links leicht angehoben, Heck rechts
    teile.append('<path d="M10,43 Q60,46.5 106,44.5 Q104,51 98,55 L28,55 Q17,50.5 10,43 Z"/>')
    # Bugspriet
    teile.append('<path d="M11,43.4 L1,36.4 L1.8,35.4 L12,42.2 Z"/>')
    # Masten (x-Position, Topp-Höhe): Fockmast, Großmast, Besanmast
    masten = [(40, 6), (64, 3), (86, 10)]
    for x, top in masten:
        teile.append(f'<rect x="{x-0.8}" y="{top}" width="1.6" height="{45.5-top}"/>')
    # Rahsegel nur an Fock- und Großmast (Bark wie die Gorch Fock)
    stufen = [(32, 40.5, 16, 18), (24, 30.2, 14, 16), (17, 22.4, 11.5, 13.5), (11, 15.4, 9, 10.5)]
    for x, top in masten[:2]:
        for y0, y1, wo, wu in stufen:
            if y0 < top + 3:
                continue
            teile.append(f'<path d="{segel(x, y0, y1, wo, wu)}"/>')
    # Besan: Gaffelsegel und Gaffeltoppsegel hinter dem Besanmast
    teile.append('<path d="M88,24 L101,19 L104,40.5 L88,40.5 Z"/>')
    teile.append('<path d="M88,22 L88,13 L99,17.6 Z"/>')
    # Vorsegel (Klüver) zwischen Bugspriet und Fockmast
    teile.append('<path d="M3,36.6 L33.5,11.5 L21,35.5 Z"/>')
    teile.append('<path d="M10,41 L32,22 L28,39.5 Z"/>')
    # Wimpel an den Mastspitzen
    for x, top in masten:
        teile.append(f'<path d="M{x+0.8},{top} L{x+7},{top+1.4} L{x+0.8},{top+2.8} Z"/>')
    inhalt = "\n    ".join(teile)
    # Welle als Linie unter dem Rumpf
    welle = ('<path d="M18,60 Q24,57.5 30,60 T42,60 T54,60 T66,60 T78,60 T90,60 T102,60" '
             f'fill="none" stroke="{farbe}" stroke-width="1.8" stroke-linecap="round"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 64" '
            f'width="108" height="64">\n  <g fill="{farbe}">\n    {inhalt}\n  </g>\n  {welle}\n</svg>\n')

ziel = sys.argv[1] if len(sys.argv) > 1 else "."
with open(f"{ziel}/kielmail-logo-light.svg", "w") as f:
    f.write(schiff("#0F2B53"))    # dunkelblau, für den Light Mode
with open(f"{ziel}/kielmail-logo-dark.svg", "w") as f:
    f.write(schiff("#D6E2F0"))    # helles Blaugrau, für den Dark Mode
