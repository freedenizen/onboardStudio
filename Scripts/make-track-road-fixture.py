#!/usr/bin/env python3
"""Writes Tests/Fixtures/track-road.onboardproj: a clip, the synthetic stadium circuit of coaching-laps.csv
and a Track Map that draws its road (#918), from edges the project carries itself. The left edge is 5 m from
the laps and the right one 7 m; both widen to 14 m along the bottom straight, and the last bend has no left
edge, so the map draws its line there. Deterministic: run it again and the file does not change."""
import importlib.util
import json
import math
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("coaching", os.path.join(HERE, "make-coaching-fixture.py"))
coaching = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coaching)

LATITUDE, LONGITUDE = 37.5, -122.0
STEP = 10.0


def edge(side):
    """Points `side` (-1 left, 1 right) of the lap, which is driven clockwise."""
    points = []
    count = round(coaching.LAP / STEP)
    for index in range(count):
        s = index * coaching.LAP / count
        bottom = 200 + coaching.BEND < s < 600 + coaching.BEND
        if side < 0 and 600 + coaching.BEND < s < 600 + 2 * coaching.BEND:
            continue
        x, y = coaching.point(s)
        ahead_x, ahead_y = coaching.point(s + 0.01)
        length = math.hypot(ahead_x - x, ahead_y - y)
        right = ((ahead_y - y) / length, -(ahead_x - x) / length)
        metres = side * (14 if bottom else 5 if side < 0 else 7)
        points.append({
            "latitude": round(LATITUDE + (y + right[1] * metres) / coaching.M_PER_DEG_LAT, 7),
            "longitude": round(
                LONGITUDE + (x + right[0] * metres) / (111_320.0 * math.cos(math.radians(LATITUDE))), 7),
        })
    return points


CAMERA, DATA = "11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"
PROJECT = {
    "schemaVersion": 18,
    "settings": {"outputWidth": 640, "outputHeight": 360, "frameRate": 30, "duration": None},
    "export": {
        "codec": "h264", "width": 640, "height": 360, "frameRate": 30, "videoBitrate": 2000000,
        "audioBitrate": 96000, "audioSampleRate": 48000, "audioChannels": 2,
    },
    "inputs": [
        {
            "id": CAMERA, "label": "Camera", "source": {"path": "../test-3s.mp4"},
            "kind": {"video": {"_0": {"trim": {"start": None, "end": None}, "includeAudio": True}}},
            "sync": {"startPositionInInput": 0, "offsetInProject": 0, "playSpeed": 1},
        },
        {
            "id": DATA, "label": "Data", "source": {"path": "../coaching-laps.csv"},
            "kind": {"data": {"_0": {
                "importerID": None, "roleOverrides": {}, "deriveSpeedFromPosition": True,
                "deriveHeadingFromPosition": True,
                "trackEdges": {
                    "left": edge(-1), "right": edge(1), "source": {"kind": "drawn", "detail": "Invented"},
                    "adjustedByHand": False, "measured": 0,
                },
            }}},
            "sync": {"startPositionInInput": 1.0, "offsetInProject": 0, "playSpeed": 1},
        },
    ],
    "displayObjects": [
        {
            "id": "aaaaaaaa-0000-0000-0000-000000000001", "label": "Map", "inputID": DATA,
            "frame": {"x": 0, "y": 0, "width": 1, "height": 1}, "opacity": 1, "isVisible": True,
            "kind": {"trackMap": {"_0": {
                "trace": "trackOnly", "showRoad": True, "roadColor": "#33363B", "roadLeastWidth": 6,
                "backgroundColor": "#000000",
            }}},
        },
    ],
}

if __name__ == "__main__":
    folder = os.path.join(HERE, "..", "Tests", "Fixtures", "track-road.onboardproj")
    os.makedirs(folder, exist_ok=True)
    text = json.dumps(PROJECT, indent=1)
    # A point a line, as a person would read them.
    text = re.sub(r'\{\s+"latitude": (\S+),\s+"longitude": (\S+)\s+\}', r'{"latitude": \1, "longitude": \2}', text)
    with open(os.path.join(folder, "project.json"), "w") as file:
        file.write(text + "\n")
