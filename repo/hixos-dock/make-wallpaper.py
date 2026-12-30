#!/usr/bin/env python3
"""Draw the live wallpaper of the HixOS Dock theme and encode it with ffmpeg.

A field of small dots with slow waves, the dotted logo in the middle. Every
wave makes a whole number of turns, so the end of the video meets its start.
usage: make-wallpaper.py <logo-dots-big.txt> <output.mp4>
"""
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np

W, H, FPS, SECONDS = 2560, 1440, 30, 16
FRAMES = FPS * SECONDS
CELL = 20                      # distance between the dots of the field
CENTRE = (1280, 679)           # the logo stands where the still wallpaper has it
LOGO_WIDTH = 541
BLUE, VIOLET = np.float32([122, 162, 247]), np.float32([187, 154, 247])
# (turns per loop, waves across the width, waves down the height, phase, weight)
WAVES = ((1, 1.6, 0.9, 0.0, 1.0), (-1, 0.7, -1.7, 2.1, 0.9),
         (2, 2.9, 1.3, 4.0, 0.5), (-2, -1.1, 2.6, 1.2, 0.45))
BITS = {(0, 0): 0x01, (0, 1): 0x02, (0, 2): 0x04, (1, 0): 0x08,
        (1, 1): 0x10, (1, 2): 0x20, (0, 3): 0x40, (1, 3): 0x80}


def background():
    """The gradient and the glow of branding/wallpaper.svg."""
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    along = (x / W + y / H) / 2
    stops = np.array([[31, 35, 53], [26, 27, 38], [22, 22, 30.0]])
    image = np.stack([np.interp(along, (0, 0.55, 1), stops[:, c]) for c in range(3)], -1)
    far = np.hypot((x / W - 0.5), (y / H - 0.47)) / 0.42
    glow = np.interp(far, (0, 0.5, 1), (0.16, 0.06, 0))[..., None]
    tint = BLUE + (VIOLET - BLUE) * np.clip(far * 2, 0, 1)[..., None]
    return (image * (1 - glow) + tint * glow).astype(np.float32)


def logo_points(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    points = np.array([(x * 2 + col, y * 4 + row)
                       for y, line in enumerate(lines) for x, char in enumerate(line)
                       if 0 < ord(char) - 0x2800 <= 0xFF
                       for (col, row), bit in BITS.items() if (ord(char) - 0x2800) & bit], float)
    points -= points.min(0)
    pitch = LOGO_WIDTH / points[:, 0].max()
    points *= pitch
    return points - points.max(0) / 2 + CENTRE, pitch * 0.39


def draw_logo(points, radius):
    """How much of each pixel the dots of the logo cover."""
    cover = np.zeros((H, W), np.float32)
    for px, py in points:
        x0, y0 = int(px - radius - 1), int(py - radius - 1)
        size = int(2 * radius + 4)
        y, x = np.mgrid[y0:y0 + size, x0:x0 + size]
        dot = np.clip(radius + 0.5 - np.hypot(x - px, y - py), 0, 1)
        part = cover[y0:y0 + size, x0:x0 + size]
        np.maximum(part, dot, out=part)
    return cover


def main(dots, output):
    base = background()
    points, radius = logo_points(dots)
    cover = draw_logo(points, radius)
    top, bottom = int(points[:, 1].min()) - 8, int(points[:, 1].max()) + 9
    left, right = int(points[:, 0].min()) - 8, int(points[:, 0].max()) + 9
    logo_area = np.s_[top:bottom, left:right]
    logo_x = np.linspace(0, 1, right - left, dtype=np.float32)
    logo_colour = BLUE + (VIOLET - BLUE) * logo_x[None, :, None]
    logo_cover = cover[logo_area][..., None]

    # The field: one value per dot, repeated over its cell
    gy, gx = np.mgrid[0:H // CELL, 0:W // CELL].astype(np.float32)
    u, v = (gx + 0.5) * CELL / W, (gy + 0.5) * CELL / H
    # No field dots behind the logo, and a soft edge around it
    dx = np.abs((gx + 0.5) * CELL - CENTRE[0]) / (LOGO_WIDTH * 0.62)
    dy = np.abs((gy + 0.5) * CELL - CENTRE[1]) / ((bottom - top) * 0.66)
    room = np.clip(((dx ** 4 + dy ** 4) ** 0.25 - 0.95) * 1.6, 0, 1)
    inside = np.hypot(*(np.mgrid[0:CELL, 0:CELL] - (CELL - 1) / 2)).astype(np.float32)
    inside = np.tile(inside, (H // CELL, W // CELL))

    def spread(values):
        return np.repeat(np.repeat(values, CELL, 0), CELL, 1)

    # Without noise the dark gradient turns into stripes
    noise = np.random.default_rng(1).uniform(-0.5, 0.5, (H, W, 1)).astype(np.float32)
    encoder = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
         "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-an",
         "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
         "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-color_range", "tv", "-c:v", "libx264", "-preset", "medium", "-crf", "20",
         "-movflags", "+faststart", output], stdin=subprocess.PIPE)

    def draw(frame):
        turn = 2 * np.pi * frame / FRAMES
        height = sum(weight * np.sin(2 * np.pi * (kx * u + ky * v) - n * turn + phase)
                     for n, kx, ky, phase, weight in WAVES) / sum(w[4] for w in WAVES)
        crest = np.clip(height * 0.5 + 0.5, 0, 1) ** 2.2 * room
        size = spread(0.6 + 4.6 * crest)
        strength = np.clip(size + 0.5 - inside, 0, 1) * spread(0.10 + 0.50 * crest) * spread(room)
        colour = BLUE + (VIOLET - BLUE) * spread(np.clip(0.5 + 0.9 * height, 0, 1))[..., None]
        image = base + (colour - base) * strength[..., None]
        # A light runs over the logo once in a loop
        light = np.exp(-((logo_x - (frame / FRAMES * 3 - 1)) / 0.16) ** 2)[None, :, None]
        part = image[logo_area]
        image[logo_area] = part + (logo_colour + (255 - logo_colour) * 0.55 * light - part) * logo_cover
        return (image + noise + 0.5).clip(0, 255).astype(np.uint8).tobytes()

    # A frame takes 100 MB while it is drawn, so only a few at a time
    workers = min(4, os.cpu_count() or 1)
    with ThreadPoolExecutor(workers) as pool:
        for first in range(0, FRAMES, workers):
            for data in pool.map(draw, range(first, min(first + workers, FRAMES))):
                encoder.stdin.write(data)
    encoder.stdin.close()
    if encoder.wait():
        raise SystemExit("ffmpeg failed")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
