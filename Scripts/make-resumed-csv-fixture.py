#!/usr/bin/env python3
"""Writes Tests/Fixtures/.resumed/racechrono-v3-resumed.csv (#1004), every value of it invented.

A RaceChrono session that was stopped after an outing and resumed for the next, exported as one CSV:
two recordings half an hour apart on a 300 m oval, five samples a second, counted by fragment_id.
Each begins with 270 m to the first crossing of the line, has three timed laps, and ends 264 m into
the lap that the stop cut short. lap_number is blank until each recording's first crossing; the
tests write it the other ways it might be from this one, since no real export has been seen. In a
hidden folder, as .archives is, so tests that add every fixture as a track day are unchanged.

Deterministic: run it again and the file does not change."""
import math
import os

START = 1767150000
RATE = 5
LAP = 300.0
RADIUS = LAP / (2 * math.pi)
LATITUDE, LONGITUDE = 20.0, -30.0
# (first second, seconds and metres of each stretch, with the number of the lap it is or None)
RECORDINGS = [
    (0.0, [(10.0, 270.0, None), (12.0, LAP, 1), (10.0, LAP, 2), (10.4, LAP, 3), (9.6, 264.0, 4)]),
    (1852.0, [(10.0, 270.0, None), (11.0, LAP, 5), (9.8, LAP, 6), (10.2, LAP, 7), (9.6, 264.0, 8)]),
]


def rows():
    travelled = 0.0
    for fragment, (first, stretches) in enumerate(RECORDINGS):
        # The angle round the oval is measured from the line, which is where a lap begins.
        around, began = LAP - stretches[0][1], first
        for index, (seconds, metres, lap) in enumerate(stretches):
            count = round(seconds * RATE)
            last = index == len(stretches) - 1
            for step in range(count + (1 if last else 0)):
                share = step / count
                angle = 2 * math.pi * (around + metres * share) / LAP
                north, east = RADIUS * math.cos(angle), RADIUS * math.sin(angle)
                yield (
                    "%.3f" % (START + began + seconds * share), str(fragment), "" if lap is None else str(lap),
                    "%.3f" % (began + seconds * share), "%.3f" % (travelled + metres * share),
                    "%.7f" % (LATITUDE + north / 111320),
                    "%.7f" % (LONGITUDE + east / (111320 * math.cos(math.radians(LATITUDE)))),
                    "%.3f" % (metres / seconds),
                )
            around, began, travelled = around + metres, began + seconds, travelled + metres


HEAD = """This file is created using RaceChrono Pro v9.1.3 ( http://racechrono.com/ ).
Format,3
Session title,"Resumed (invented)"
Session type,Lap timing
Track name,"Invented Oval"
Driver name,
Created,31/12/2025,02:54
Note,

timestamp,fragment_id,lap_number,elapsed_time,distance_traveled,latitude,longitude,speed
unix time,,,s,m,deg,deg,m/s
,,,,,100: gps,100: gps,100: gps
"""

if __name__ == "__main__":
    fixtures = os.path.join(os.path.dirname(__file__), "..", "Tests", "Fixtures")
    path = os.path.join(fixtures, ".resumed", "racechrono-v3-resumed.csv")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="\n") as file:
        file.write(HEAD)
        file.writelines(",".join(row) + "\n" for row in rows())
