#!/usr/bin/env python3
"""Writes the pictures in Tests/Fixtures/.aerial/ for a circuit's aerial photo (#918).

aerial.png is an invented place from above: fields in squares of two greens, paths between them, and a
block of its own colour in each corner — red north-east, blue north-west, yellow south-east, white
south-west — so a test can tell which way up and which way round it was laid. blank.png is what the
service answers outside its coverage: transparent all over. No picture of anywhere real.

circuit.png is the same kind of place with a road in it, for measuring a circuit's edges: the synthetic
stadium of make-coaching-fixture.py, whose laps .circuit/coaching-laps-at-circuit.csv has, over the very box
the app asks for to go round them. The road reaches 5.5 m to the left of those laps and 6.5 m to the right.
A shadow lies over its left edge in two places and other tarmac adjoins its right one in a third, so there
are three stretches to check.

Deterministic: run it again and the files do not change."""
import csv
import importlib.util
import math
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


scripts = os.path.dirname(os.path.abspath(__file__))
fixtures = os.path.join(os.path.dirname(scripts), "Tests/Fixtures")
spec = importlib.util.spec_from_file_location("coaching", os.path.join(scripts, "make-coaching-fixture.py"))
coaching = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coaching)

# Metres in a degree, as GeoBox and the coaching fixture have them; the box as AerialPhotoLookup makes it.
PER_LATITUDE, PER_LONGITUDE_AT_EQUATOR = 110_540.0, 111_320.0
PADDING, STEPS_PER_DEGREE, PIXEL_METERS = 150.0, 1_000.0, 0.6
ORIGIN = (39.54033, -122.33069)

TARMAC, SHOULDER = (112, 112, 116), (176, 156, 124)
LEFT_METERS, RIGHT_METERS, SHOULDER_METERS = 5.5, 6.5, 14.0
SHADOWS = [(60.0, 100.0), (640.0, 670.0)]
APRON = (500.0, 580.0)


def box_round_the_laps():
    """West, south, east, north."""
    with open(os.path.join(fixtures, ".circuit/coaching-laps-at-circuit.csv")) as f:
        rows = list(csv.DictReader(line for line in f if not line.startswith("#")))
    latitudes = [float(row["Latitude"]) for row in rows]
    longitudes = [float(row["Longitude"]) for row in rows]
    middle = (min(latitudes) + max(latitudes)) / 2
    up = PADDING / PER_LATITUDE
    across = PADDING / (PER_LONGITUDE_AT_EQUATOR * math.cos(math.radians(middle)))
    return (
        math.floor((min(longitudes) - across) * STEPS_PER_DEGREE) / STEPS_PER_DEGREE,
        math.floor((min(latitudes) - up) * STEPS_PER_DEGREE) / STEPS_PER_DEGREE,
        math.ceil((max(longitudes) + across) * STEPS_PER_DEGREE) / STEPS_PER_DEGREE,
        math.ceil((max(latitudes) + up) * STEPS_PER_DEGREE) / STEPS_PER_DEGREE)


def whereabouts(x, y):
    """The distance round the stadium of the place nearest (x, y), and the metres right of its line."""
    half, radius, bend = coaching.STRAIGHT / 2, coaching.RADIUS, coaching.BEND
    if abs(x) <= half:
        return (x % coaching.LAP, -y) if y >= -radius else (2 * half + bend - x, y + 2 * radius)
    away = math.hypot(abs(x) - half, y + radius)
    if x > 0:
        return half + radius * math.atan2(x - half, y + radius) % coaching.LAP, radius - away
    return 3 * half + bend + radius * math.atan2(-half - x, -radius - y), radius - away


WEST, SOUTH, EAST, NORTH = box_round_the_laps()
DEGREES = PIXEL_METERS / PER_LATITUDE
ROUND_WIDTH, ROUND_HEIGHT = round((EAST - WEST) / DEGREES), round((NORTH - SOUTH) / DEGREES)


def circuit_pixel(column, row):
    longitude = WEST + (column + 0.5) * (EAST - WEST) / ROUND_WIDTH
    latitude = NORTH - (row + 0.5) * (NORTH - SOUTH) / ROUND_HEIGHT
    x = (longitude - ORIGIN[1]) * PER_LONGITUDE_AT_EQUATOR * math.cos(math.radians(ORIGIN[0]))
    y = (latitude - ORIGIN[0]) * PER_LATITUDE
    along, right = whereabouts(x, y)
    if -LEFT_METERS <= right <= RIGHT_METERS:
        colour = TARMAC
    elif 0 < right < 17 and APRON[0] < along < APRON[1]:
        colour = TARMAC
    elif abs(right) < SHOULDER_METERS:
        colour = SHOULDER
    else:
        field = (column // 160 + row // 160) % 2
        colour = (96, 124, 70) if field else (124, 126, 84)
    if right < -2 and right > -30 and any(first < along < last for first, last in SHADOWS):
        colour = tuple(int(level * 0.35) for level in colour)
    return (*colour, 255)


folder = os.path.join(fixtures, ".aerial")
os.makedirs(folder, exist_ok=True)
write(os.path.join(folder, "aerial.png"), WIDTH, HEIGHT, pixel)
write(os.path.join(folder, "blank.png"), 200, 200, lambda x, y: (0, 0, 0, 0))
write(os.path.join(folder, "circuit.png"), ROUND_WIDTH, ROUND_HEIGHT, circuit_pixel)
