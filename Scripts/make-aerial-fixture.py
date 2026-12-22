#!/usr/bin/env python3
"""Writes the pictures in Tests/Fixtures/.aerial/ for a circuit's aerial photo (#918).

aerial.png is an invented place from above: fields in squares of two greens, paths between them, and a
block of its own colour in each corner — red north-east, blue north-west, yellow south-east, white
south-west — so a test can tell which way up and which way round it was laid. blank.png is what the
service answers outside its coverage: transparent all over. No picture of anywhere real.
Deterministic: run it again and the files do not change."""
import os
import struct
import zlib

WIDTH, HEIGHT, SQUARE, CORNER = 480, 480, 40, 48


def pixel(x, y):
    west, east = x < CORNER, x >= WIDTH - CORNER
    north, south = y < CORNER, y >= HEIGHT - CORNER
    if north and east:
        return (210, 40, 30, 255)
    if north and west:
        return (40, 70, 200, 255)
    if south and east:
        return (230, 200, 40, 255)
    if south and west:
        return (245, 245, 245, 255)
    if x % SQUARE < 2 or y % SQUARE < 2:
        return (176, 160, 128, 255)
    return (112, 132, 80, 255) if (x // SQUARE + y // SQUARE) % 2 else (134, 128, 88, 255)


def write(path, width, height, colour):
    rows = b"".join(b"\0" + b"".join(bytes(colour(x, y)) for x in range(width)) for y in range(height))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    with open(path, "wb") as out:
        out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows, 9)))
        out.write(chunk(b"IEND", b""))


folder = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Tests/Fixtures/.aerial")
os.makedirs(folder, exist_ok=True)
write(os.path.join(folder, "aerial.png"), WIDTH, HEIGHT, pixel)
write(os.path.join(folder, "blank.png"), 200, 200, lambda x, y: (0, 0, 0, 0))
