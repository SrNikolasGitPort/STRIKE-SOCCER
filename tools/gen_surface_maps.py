#!/usr/bin/env python3
"""Bake tileable turf and fabric surface maps."""
from math import cos, pi, sin, sqrt
from pathlib import Path
from random import Random
from struct import pack
from zlib import compress, crc32

SIZE = 512
MASK = SIZE - 1


def turf_pixels() -> bytes:
    rng = Random(381)
    heights = [[0.0] * SIZE for _ in range(SIZE)]
    for _ in range(43_000):
        x, y = rng.randrange(SIZE), rng.randrange(SIZE)
        length = rng.randrange(3, 10)
        blade = rng.uniform(0.14, 0.92)
        lean = rng.choice((-1, 0, 1))
        for tip in range(length):
            row = heights[(y + tip) & MASK]
            i = (x + tip * lean // 3) & MASK
            row[i] = max(row[i], blade * (1.0 - 0.65 * tip / length))

    def byte(v: float) -> int:
        return round(255 * max(0.0, min(1.0, v)))

    pixels = bytearray()
    for y, row in enumerate(heights):
        pixels.append(0)  # PNG scanline filter: none
        above, below = heights[(y - 1) & MASK], heights[(y + 1) & MASK]
        for x, h in enumerate(row):
            dx = row[(x + 1) & MASK] - row[(x - 1) & MASK]
            dy = below[x] - above[x]
            shade = 0.24 + h * 0.67 + rng.uniform(-0.08, 0.08)
            pixels.extend((byte(shade), byte(0.5 - dx * 0.44), byte(0.5 - dy * 0.44)))
    return bytes(pixels)


def chunk(tag: bytes, data: bytes) -> bytes:
    return pack(">I", len(data)) + tag + data + pack(">I", crc32(tag + data))


def weave_pixels(size: int) -> bytes:
    """Alternating thread relief in a tangent-space normal map."""
    pixels = bytearray()
    for y in range(size):
        pixels.append(0)
        v = 2 * pi * y / 16
        for x in range(size):
            u = 2 * pi * x / 16
            nx = 0.23 * sin(2 * u) * cos(v)
            ny = 0.23 * sin(2 * v) * cos(u)
            nz = sqrt(1 - nx * nx - ny * ny)
            pixels.extend(round(127.5 * (1 + n)) for n in (nx, ny, nz))
    return bytes(pixels)


def save_png(asset: Path, size: int, pixels: bytes) -> None:
    asset.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
        + chunk(b"tEXt", b"Software\0CodeRabbit Agent; Strike Soccer surface baker")
        + chunk(b"IDAT", compress(pixels, 9))
        + chunk(b"IEND", b"")
    )


if __name__ == "__main__":
    assets = Path(__file__).resolve().parents[1] / "game/assets/textures"
    save_png(assets / "field/turf_surface.png", SIZE, turf_pixels())
    save_png(assets / "kits/fabric_normal.png", 256, weave_pixels(256))
