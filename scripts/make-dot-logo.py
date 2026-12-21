#!/usr/bin/env python3
"""Draw the dotted HixOS logo from Braille art in branding/.

Every raised Braille dot becomes a circle, so the pictures match the logo in
the terminal. logo-dots-big.txt is for large pictures, logo-dots.txt for small
ones, where the dots of the big one would merge into a line. Writes logo.svg,
logo-tokyo-night.svg (the icon) and the logo in both wallpapers. Run it after
changing the Braille files and commit the results.
"""
import pathlib
import re

BRANDING = pathlib.Path(__file__).resolve().parent.parent / "branding"
PITCH = 10            # distance between dots
RADIUS = 3.9
# Bit of each dot in a Braille cell, by (column, row)
BITS = {(0, 0): 0x01, (0, 1): 0x02, (0, 2): 0x04, (1, 0): 0x08,
        (1, 1): 0x10, (1, 2): 0x20, (0, 3): 0x40, (1, 3): 0x80}
TOKYO = ("#7aa2f7", "#bb9af7")
GREY = "#8a8378"


class Logo:
    def __init__(self, name):
        lines = (BRANDING / name).read_text(encoding="utf-8").splitlines()
        points = [((x * 2 + col) * PITCH, (y * 4 + row) * PITCH)
                  for y, line in enumerate(lines) for x, char in enumerate(line)
                  if 0 < ord(char) - 0x2800 <= 0xFF
                  for (col, row), bit in BITS.items() if (ord(char) - 0x2800) & bit]
        left = min(x for x, _ in points)
        top = min(y for _, y in points)
        self.points = [(x - left, y - top) for x, y in points]
        self.width = max(x for x, _ in self.points)
        self.height = max(y for _, y in self.points)

    def circles(self, fill):
        return "".join(f'<circle cx="{x:g}" cy="{y:g}" r="{RADIUS}" fill="{fill}"/>'
                       for x, y in self.points)

    def gradient(self):
        return (f'<defs><linearGradient id="dots" gradientUnits="userSpaceOnUse" '
                f'x1="0" y1="0" x2="{self.width:g}" y2="0">'
                f'<stop offset="0" stop-color="{TOKYO[0]}"/>'
                f'<stop offset="1" stop-color="{TOKYO[1]}"/></linearGradient></defs>')

    def svg(self, tokyo):
        m = RADIUS + 4
        w, h = self.width + 2 * m, self.height + 2 * m
        body = self.gradient() + self.circles("url(#dots)") if tokyo else self.circles(GREY)
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{-m:g} {-m:g} {w:g} {h:g}" '
                f'width="{w:g}" height="{h:g}">{body}</svg>\n')

    def group(self, cx, cy, width):
        scale = width / self.width
        return (f'<g id="logo" transform="translate({cx - width / 2:.1f} '
                f'{cy - self.height * scale / 2:.1f}) scale({scale:.4f})">'
                f'{self.gradient()}{self.circles("url(#dots)")}</g>')


def write(name, text):
    (BRANDING / name).write_bytes(text.encode())


big = Logo("logo-dots-big.txt")
small = Logo("logo-dots.txt")
write("logo.svg", big.svg(tokyo=False))
write("logo-tokyo-night.svg", small.svg(tokyo=True))

# Wallpapers: the one line with the logo, centred on the given point.
# The boot menu one is shown at half size, at 1920x1080.
for name, logo, cx, cy, width in (("wallpaper.svg", big, 1921, 1018, 812),
                                  ("wallpaper-boot.svg", small, 1921, 1647, 487)):
    text = (BRANDING / name).read_text(encoding="utf-8")
    text, count = re.subn(r'^(<path transform=.*|<g id="logo".*)$',
                          lambda _: logo.group(cx, cy, width), text, flags=re.M)
    if count != 1:
        raise SystemExit(f"{name}: expected one logo line, found {count}")
    write(name, text)
for name, logo in (("big", big), ("small", small)):
    print(f"{name}: {len(logo.points)} dots, {logo.width:g} x {logo.height:g}")
