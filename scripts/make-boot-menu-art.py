#!/usr/bin/env python3
"""Draw the pictures of the system chooser (rEFInd) as SVG in branding/boot-menu.

Two open hands made of dots, one holds the HixOS logo, the other one the four
panes of Windows. rEFInd draws a picture under the selected tile, so the dots
of a tile are half-transparent: they are grey over the dark background and light
up when the coloured picture appears under them. A picture for each system,
red for HixOS and blue for Windows, needs our patch in repo/refind-hixos.

Needs numpy. Run it after a change and commit the results.
"""
import math
import pathlib

import numpy as np

BRANDING = pathlib.Path(__file__).resolve().parent.parent / "branding"
OUT = BRANDING / "boot-menu"
ICON = 368            # big_icon_size in refind.conf
TILE = ICON * 9 // 8  # size of the selection picture, fixed by rEFInd
SMALL = 48            # small_icon_size
SMALL_TILE = SMALL * 4 // 3
CARD_INSET = 20       # dark room around the card, the glow shines there
GRID = 84             # dots across a tile
PITCH = ICON / GRID
BACKGROUND = "#16161e"
CARD = "#1a1b26"
RED, BLUE, GREY = "#ff2a3c", "#1f7bff", "#8a90a8"
# How much of the picture under a dot stays hidden
HAND_ALPHA, SIGN_ALPHA, TEXT_ALPHA = 0.26, 0.42, 0.80

FONT = {  # 5x7 dots
    "H": "10001 10001 10001 11111 10001 10001 10001",
    "O": "01110 10001 10001 10001 10001 10001 01110",
    "S": "01111 10000 10000 01110 00001 00001 11110",
    "W": "10001 10001 10001 10101 10101 11011 10001",
    "d": "00001 00001 01101 10011 10001 10011 01101",
    "i": "00100 00000 01100 00100 00100 00100 01110",
    "n": "00000 00000 10110 11001 10001 10001 10001",
    "o": "00000 00000 01110 10001 10001 10001 01110",
    "s": "00000 00000 01111 10000 01110 00001 11110",
    "w": "00000 00000 10001 10001 10101 10101 01010",
    "x": "00000 00000 10001 01010 00100 01010 10001",
}


# ---------- the hand: distance to a few capsules and an ellipsoid ----------
def capsule(p, a, b, ra, rb):
    a, b = np.array(a), np.array(b)
    ab = b - a
    t = np.clip(((p - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * ab, axis=-1) - (ra + (rb - ra) * t)


def smooth_min(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b + (a - b) * h - k * h * (1 - h)


FINGERS = (  # x at the palm, x at the tip, length, thickness
    (-0.75, -1.12, 0.86, 0.200),
    (-0.27, -0.40, 1.10, 0.225),
    (0.24, 0.33, 1.06, 0.225),
    (0.70, 1.02, 0.78, 0.185),
)


def hand(p):
    q = (p - np.array([0, -0.05, -0.15])) / np.array([1.02, 0.40, 0.95])
    d = (np.linalg.norm(q, axis=-1) - 1) * 0.40
    # Wrist, going away from the viewer
    d = smooth_min(d, capsule(p, (0, -0.12, -0.7), (0, -0.25, -2.4), 0.42, 0.42), 0.25)
    # Ball of the thumb and the edge of the palm, with a hollow between them
    d = smooth_min(d, capsule(p, (0.62, 0.14, -0.55), (0.66, 0.10, 0.10), 0.30, 0.22), 0.12)
    d = smooth_min(d, capsule(p, (-0.68, 0.12, -0.55), (-0.70, 0.08, 0.20), 0.24, 0.20), 0.12)
    hollow = np.linalg.norm((p - np.array([-0.02, 0.62, -0.05])) / np.array([0.62, 0.46, 0.75]), axis=-1)
    d = -smooth_min(-d, (hollow - 1) * 0.46, 0.10)
    for x0, x1, length, r in FINGERS:
        first = (x0 + (x1 - x0) * 0.5, 0.02, 0.62 + length * 0.42)
        second = (x0 + (x1 - x0) * 0.85, 0.16, 0.62 + length * 0.80)
        tip = (x1, 0.50, 0.62 + length * 0.93)
        finger = capsule(p, (x0, 0.0, 0.42), first, r * 1.08, r)
        finger = smooth_min(finger, capsule(p, first, second, r, r * 0.94), 0.03)
        finger = smooth_min(finger, capsule(p, second, tip, r * 0.95, r * 0.80), 0.03)
        d = smooth_min(d, finger, 0.05)
    # Thumb to the side
    d = smooth_min(d, capsule(p, (0.70, 0.12, -0.35), (1.30, 0.34, -0.10), 0.27, 0.22), 0.14)
    return smooth_min(d, capsule(p, (1.30, 0.34, -0.10), (1.78, 0.62, 0.0), 0.215, 0.165), 0.04)


def render_hand(mirror, grid=GRID):
    """Brightness 0..1 for every dot of the grid, -1 outside."""
    pitch = math.radians(40)
    look = np.array([0, -math.sin(pitch), -math.cos(pitch)])
    up = np.array([0, math.cos(pitch), -math.sin(pitch)])
    scale, cx, cy = 4.15 / grid, 0.34, -0.36
    ys, xs = np.mgrid[0:grid, 0:grid]
    sx = (xs - grid / 2 + 0.5) * scale
    if mirror:
        sx = -sx
    sx = sx + cx
    sy = (grid * 0.555 - ys) * scale + cy
    p = sx[..., None] * np.array([1.0, 0, 0]) + sy[..., None] * up - look * 4
    travelled = np.zeros(sx.shape)
    for _ in range(160):
        step = hand(p) * 0.75
        travelled += step
        p = p + step[..., None] * look
    hit = (np.abs(hand(p)) < 0.01) & (travelled < 9)
    e = 1e-3
    normal = np.stack([hand(p + e * np.eye(3)[i]) - hand(p - e * np.eye(3)[i]) for i in range(3)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True) + 1e-9
    # A light over the shoulder on the thumb side, a weak one from the front
    light = np.array([0.55, 0.62, 0.56])
    light /= np.linalg.norm(light)
    diffuse = np.clip(normal @ light, 0, 1)
    front = np.clip(-(normal @ look), 0, 1)
    # Folds and gaps between the fingers are darker
    open_air = np.ones(sx.shape)
    for k in (0.08, 0.18, 0.34):
        open_air -= np.clip(k - hand(p + k * normal), 0, None) * 1.5 / (k * 3)
    # The wrist fades away in the dark
    fade = np.clip((p[..., 2] + 1.25) / 0.8, 0, 1)
    value = (0.05 + 0.95 * diffuse ** 2.2) * np.clip(open_air, 0, 1) ** 1.6
    value = np.clip(value * (0.35 + 0.65 * front), 0, 1) * fade
    return np.where(hit & (fade > 0.05), value, -1)


# ---------- signs above the palm and the names, as dots ----------
def logo_dots():
    bits = {(0, 0): 1, (0, 1): 2, (0, 2): 4, (1, 0): 8, (1, 1): 16, (1, 2): 32, (0, 3): 64, (1, 3): 128}
    lines = (BRANDING / "logo-dots.txt").read_text(encoding="utf-8").splitlines()
    dots = [(x * 2 + c, y * 4 + r) for y, line in enumerate(lines) for x, ch in enumerate(line)
            if 0 < ord(ch) - 0x2800 <= 0xFF for (c, r), bit in bits.items() if (ord(ch) - 0x2800) & bit]
    left, top = min(x for x, _ in dots), min(y for _, y in dots)
    return [(x - left, y - top) for x, y in dots]


def windows_dots():
    size, gap = 13, 2
    return [(x + ox, y + oy) for ox in (0, size + gap) for oy in (0, size + gap)
            for x in range(size) for y in range(size)]


def text_dots(text):
    dots = []
    for i, char in enumerate(text):
        for y, row in enumerate(FONT[char].split()):
            dots += [(i * 6 + x, y) for x, bit in enumerate(row) if bit == "1"]
    return dots


def place(dots, cx, cy, pitch):
    """Pixel positions of grid dots, centred on a point."""
    w, h = max(x for x, _ in dots), max(y for _, y in dots)
    return [(cx + (x - w / 2) * pitch, cy + (y - h / 2) * pitch) for x, y in dots]


# ---------- SVG ----------
def svg(size, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" '
            f'width="{size}" height="{size}">{body}</svg>\n')


def write(name, text):
    (OUT / name).write_bytes(text.encode())
    print(f"{name}: {len(text) // 1024} KiB")


def circles(dots):
    return "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.2f}"/>' for x, y, r in dots)


def see_through(size, inset, radius, layers):
    """A dark card where every layer of dots lets some of the light through."""
    card = f'<rect x="{inset}" y="{inset}" width="{size - 2 * inset}" height="{size - 2 * inset}" rx="{radius}"'
    mask = f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="{size}" height="{size}">{card} fill="#fff"/>'
    body = f'{card} fill="{CARD}"/>'
    for dots, alpha, colour in layers:
        level = round(alpha * 255)
        mask += f'<g fill="#{level:02x}{level:02x}{level:02x}">{circles(dots)}</g>'
        body += f'<g fill="{colour}">{circles(dots)}</g>'
    return svg(size, f'{mask}</mask><g mask="url(#m)">{body}</g>')


def tile(name, title, sign, sign_pitch, sign_radius, mirror):
    value = render_hand(mirror)
    sign_px = place(sign, ICON / 2, ICON * 0.265, sign_pitch)
    title_px = place(text_dots(title), ICON / 2, ICON * 0.875, 3.6)
    taken = np.array(sign_px)
    hand_px = []
    for y in range(GRID):
        for x in range(GRID):
            if value[y, x] < 0:
                continue
            px, py = (x + 0.5) * PITCH, (y + 0.5) * PITCH
            # Leave some air around the sign
            if np.min(np.hypot(taken[:, 0] - px, taken[:, 1] - py)) < PITCH * 1.5:
                continue
            hand_px.append((px, py, PITCH * (0.13 + 0.39 * math.sqrt(value[y, x]))))
    write(name, see_through(ICON, CARD_INSET, 26, [
        (hand_px, HAND_ALPHA, "#c8c8d4"),
        ([(x, y, sign_radius) for x, y in sign_px], SIGN_ALPHA, "#ffffff"),
        ([(x, y, 1.6) for x, y in title_px], TEXT_ALPHA, "#e8e8f0"),
    ]))


def selection(name, size, reach, radius, colour):
    """One flat colour that shines through the dots, and a soft light around the card."""
    edge = reach - 2
    box = (f'x="{edge}" y="{edge}" width="{size - 2 * edge}" height="{size - 2 * edge}" '
           f'rx="{radius + 2}" fill="{colour}"')
    # The blur has to end before the edge of the picture
    write(name, svg(size, f'<defs><filter id="b" filterUnits="userSpaceOnUse" x="0" y="0" width="{size}" '
                          f'height="{size}"><feGaussianBlur stdDeviation="{reach / 3.2:.1f}"/></filter></defs>'
                          f'<rect {box} filter="url(#b)"/><rect {box}/>'))


def background():
    write("background.svg", f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1920 1080" width="1920" '
                            f'height="1080"><rect width="1920" height="1080" fill="{BACKGROUND}"/></svg>\n')


def tool(name, rows):
    dots = [(x, y) for y, row in enumerate(rows) for x, char in enumerate(row) if char == "#"]
    px = place(dots, SMALL / 2, SMALL / 2, 3.2)
    write(name, see_through(SMALL, 0, 10, [([(x, y, 1.35) for x, y in px], 0.45, "#c0caf5")]))


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    background()
    tile("os_hixos.svg", "HixOS", logo_dots(), 2.3, 1.08, mirror=True)
    tile("os_windows.svg", "Windows", windows_dots(), 2.9, 1.25, mirror=False)
    reach = (TILE - ICON) // 2 + CARD_INSET
    selection("selection_HixOS.svg", TILE, reach, 26, RED)
    selection("selection_Windows.svg", TILE, reach, 26, BLUE)
    selection("selection_big.svg", TILE, reach, 26, GREY)
    selection("selection_small.svg", SMALL_TILE, (SMALL_TILE - SMALL) // 2, 10, GREY)
    tool("func_firmware.svg", (
        "....###....", ".#..###..#.", "###########", ".#########.", ".###...###.", "####...####",
        ".###...###.", ".#########.", "###########", ".#..###..#.", "....###...."))
    tool("func_shutdown.svg", (
        ".....#.....", ".....#.....", "..#..#..#..", ".#...#...#.", "#....#....#", "#....#....#",
        "#.........#", "#.........#", ".#.......#.", "..#.....#..", "...#####..."))
