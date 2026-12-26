#!/usr/bin/env python3
"""Render the notebook app marks as antialiased RGB PNGs using Python 3.9+."""

from pathlib import Path
import struct
import zlib


MOBILE = Path(__file__).resolve().parents[1] / "apps" / "mobile"
ANDROID_RES = MOBILE / "android" / "app" / "src" / "main" / "res"
INDIGO = (0x46, 0x46, 0xA3)
TEAL = (0x26, 0x65, 0x5E)
PAPER = (0xF7, 0xF7, 0xF3)
SHADOW = (0x37, 0x37, 0x83)
LAVENDER = (0xCE, 0xCD, 0xF3)
RULE = (0xD7, 0xD8, 0xE8)

ICONS = (
    ("icons/apple-touch-icon-180.png", 180, 1.0),
    ("icons/Icon-192.png", 192, 1.0),
    ("icons/Icon-512.png", 512, 1.0),
    ("icons/Icon-maskable-192.png", 192, 0.88),
    ("icons/Icon-maskable-512.png", 512, 0.88),
    ("favicon.png", 64, 1.12),
)

ANDROID_DENSITIES = (
    ("mdpi", 48),
    ("hdpi", 72),
    ("xhdpi", 96),
    ("xxhdpi", 144),
    ("xxxhdpi", 192),
)


def rounded_box(x, y, left, top, right, bottom, radius):
    nearest_x = min(max(x, left + radius), right - radius)
    nearest_y = min(max(y, top + radius), bottom - radius)
    return (x - nearest_x) ** 2 + (y - nearest_y) ** 2 <= radius**2


def stroke(x, y, start, end, width):
    ax, ay = start
    bx, by = end
    dx, dy = bx - ax, by - ay
    position = ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)
    position = min(1, max(0, position))
    return (x - ax - dx * position) ** 2 + (y - ay - dy * position) ** 2 <= (
        width / 2
    ) ** 2


def notebook(x, y):
    """Sample the emblem on a 100-unit square, from the top layer down."""
    if not (20 <= x <= 80 and 19 <= y <= 83):
        return INDIGO

    if rounded_box(x, y, 26, 19, 70, 76, 9):
        if stroke(x, y, (46, 49), (52, 55), 4.5) or stroke(
            x, y, (52, 55), (62, 43), 4.5
        ):
            return PAPER
        if (x - 54) ** 2 + (y - 49) ** 2 <= 13**2:
            return TEAL
        if rounded_box(x, y, 43, 66, 62, 68.5, 1.25):
            return RULE
        if rounded_box(x, y, 35, 27, 37.5, 68.5, 1.25):
            return RULE
        if abs(x - 58) + abs(y - 30) <= 4:
            return TEAL
        if any(
            rounded_box(x, y, 20, row - 2, 33, row + 2, 2)
            for row in (33, 47, 61)
        ):
            return INDIGO
        return PAPER

    if any(
        rounded_box(x, y, 20, row - 2, 33, row + 2, 2)
        for row in (33, 47, 61)
    ):
        return LAVENDER
    if rounded_box(x, y, 31, 24, 75, 80, 9):
        return LAVENDER
    if rounded_box(x, y, 32, 28, 77, 83, 9):
        return SHADOW
    return INDIGO


def chunk(name, data):
    return (
        struct.pack(">I", len(data))
        + name
        + data
        + struct.pack(">I", zlib.crc32(name + data))
    )


def render_png(size, scale):
    # Supersample four subpixels per output pixel for smooth corners and strokes.
    step = 100 / (size * scale)
    coordinates = [
        50 + (sample / 2 + 0.25 - size / 2) * step for sample in range(2 * size)
    ]
    rows = bytearray()
    for y in range(0, 2 * size, 2):
        rows.append(0)  # PNG filter type: none.
        for x in range(0, 2 * size, 2):
            samples = (
                notebook(coordinates[x], coordinates[y]),
                notebook(coordinates[x + 1], coordinates[y]),
                notebook(coordinates[x], coordinates[y + 1]),
                notebook(coordinates[x + 1], coordinates[y + 1]),
            )
            rows.extend((sum(channel) + 2) // 4 for channel in zip(*samples))

    header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(rows, 9))
        + chunk(b"IEND", b"")
    )


def main():
    for name, size, scale in ICONS:
        path = MOBILE / "web" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(render_png(size, scale))

    for density, size in ANDROID_DENSITIES:
        path = ANDROID_RES / f"mipmap-{density}" / "ic_launcher.png"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(render_png(size, 1.0))


if __name__ == "__main__":
    main()
