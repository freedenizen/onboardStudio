#!/usr/bin/env python3
"""Writes the RaceChrono archive fixtures (#68, #921, #1002), every value of them invented.

Tests/Fixtures/session.rcz: a GPS, an accelerometer, a gyro and a CAN-bus logger whose two channels
are of types RaceChronoChannelTypes does not know, so they come in as numbers: one that climbs as
an engine speed does (29001) and one that is off and then on as a brake is (94569, which is type
29033 at position 2).

Tests/Fixtures/.archives/named-channels.rcz: vehicle channels whose types are known, beside ones
that are not, from a CAN-bus logger (device type 12), an OBD-II reader (5) and a device of a type
not met yet (7). The CAN bus comes before the GPS in the zip. In a hidden folder, as .circuit is,
so tests that add every fixture as a track day are unchanged.

Tests/Fixtures/.archives/resumed.rcz: a session that was stopped twice and resumed twice (#1002), so
three recordings: the members at the top of the zip, then resume_1/ and resume_2/. The first and
the last have two timed laps and the lap being driven when the session was stopped; the middle
one is a third of a second from the GPS alone, as when the logger is started by mistake. Distance
starts from zero in each, and session.json lists the laps of all three.

Tests/Fixtures/.archives/resumed-day.rcz: a whole track day in one session, laid out as the archive
#1002 was reported with: five recordings, four of them outings of six to eight timed laps round a
300 m oval and one a few seconds in the paddock with the car's reader listed and silent. Each
outing begins with an out-lap that is no lap of the file's and ends part-way round the lap the
stop cut short; two laps that were finished are marked invalid; the fastest lap of the day is in
the last outing, and session.json's totals are those of the five together.

A channel's id is its type + (position << 15) + (number << 20); docs/formats.md has the layout.
Deterministic: run it again and the files do not change."""
import json
import math
import os
import struct
import zipfile

START = 1787528100000
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Tests", "Fixtures")


def channel_id(kind, position=0, number=0):
    return kind + (position << 15) + (number << 20)


def packed(code, values):
    return struct.pack("<%d%s" % (len(values), code), *values)


def int64s(values):
    return packed("q", values)


def int32s(values):
    return packed("i", [int(v) for v in values])


def gps(device=100, count=40):
    """40 ms apart, north at 28 to 34 m/s."""
    steps = range(count)
    prefix = "channel_1_%d_0_" % device
    positions = [v for i in steps for v in (228966150 + 150 * i, -734724000)]
    return [
        (prefix + "1_1", int64s([START + 40 * i for i in steps])),
        (prefix + "2_1", int64s([1120 * i for i in steps])),
        (prefix + "3_1", int32s(positions)),
        (prefix + "4_0", int32s([28000 + i * 6000 / (count - 1) for i in steps])),
        (prefix + "5_0", int32s([12000 + 50 * i for i in steps])),
        (prefix + "6_0", int32s([90000 + 100 * i for i in steps])),
        (prefix + "46_0", int32s([92000] * count)),
        (prefix + "30002_0", int32s([13] * count)),
        (prefix + "30003_0", int32s([3] * count)),
        (prefix + "30007_0", int32s([400] * count)),
    ]


def imu(kind, device, channel, values):
    """One more record than the GPS has, as a real accelerometer or gyro may."""
    prefix = "channel_%d_%d_0_" % (kind, device)
    return [
        (prefix + "1_1", int64s([START + 40 * i for i in range(len(values))])),
        (prefix + "%d_0" % channel, int32s(values)),
    ]


def imu_distance(kind, device, count=41):
    """The GPS's distance again, on this device's clock (#789)."""
    return [("channel_%d_%d_0_2_1" % (kind, device), int64s([1120 * min(i, 39) for i in range(count)]))]


def vehicle(kind, device, channel, values, step=100, metres=1000):
    """A CAN bus's or an OBD-II reader's channel: its own times and distances, and float64 values."""
    prefix = "channel_%d_%d_%d_" % (kind, device, channel)
    return [
        (prefix + "1_1", int64s([START + step * i for i in range(len(values))])),
        (prefix + "2_1", int64s([metres * i for i in range(len(values))])),
        ("channel2_%d_%d_%d_%d_3" % (kind, device, channel, channel), packed("d", values)),
    ]


def descriptions(devices):
    session = {
        "version": 1, "trackId": 301, "trackName": "Synthetic", "firstTimestamp": START,
        "latestTimestamp": START + 1560, "lengthDistance": 43680, "lengthTime": 1560, "bestLaptime": 800,
        "optimalLaptime": 760, "firstPositionLatitude": 228966150, "firstPositionLongitude": -734724000,
        "laps": [
            {"number": 1, "startTimestamp": START, "finishTimestamp": START + 800, "isInvalid": False},
            {"number": 2, "startTimestamp": START + 800, "finishTimestamp": START + 1560, "isInvalid": True},
        ],
    }
    fragment = {
        "version": 1, "firstTimestamp": START, "primaryGpsDeviceIndex": 100, "imuAccDevice": 101,
        "imuGyroDevice": 102, "devices": {"items": devices},
    }
    return [
        ("session.json", json.dumps(session).encode()),
        ("trackId.json", json.dumps({"id": 301}).encode()),
        ("sessionfragment.json", json.dumps(fragment).encode()),
    ]


def write(path, members):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in members:
            info = zipfile.ZipInfo(name, date_time=(2026, 9, 22, 11, 42, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data)


def session():
    devices = [
        {"id": 100, "model": 121, "type": 1}, {"id": 101, "model": 121, "type": 2},
        {"id": 102, "model": 121, "type": 3}, {"id": 200, "model": 404, "type": 12},
    ]
    return (
        descriptions(devices)
        + gps()
        + imu(2, 101, 9, [4000 * math.sin(i / 6) for i in range(41)])
        + imu(3, 102, 14, [3000 * math.cos(i / 5) for i in range(41)])
        + vehicle(12, 200, channel_id(29033, position=2), [0.0] * 8 + [11200.0] * 8)
        + vehicle(12, 200, channel_id(29001), [4100.0 + 40 * i for i in range(32)], step=50, metres=500)
        + imu_distance(2, 101)
        + imu_distance(3, 102)
    )


def named_channels():
    devices = [
        {"id": 200, "model": 404, "type": 12}, {"id": 100, "model": 121, "type": 1},
        {"id": 201, "model": 405, "type": 5}, {"id": 202, "model": 406, "type": 7},
    ]

    def ramp(first, step):
        return [float(first + step * i) for i in range(16)]

    can = [
        (channel_id(4), ramp(28, 0.5)),  # the car's own speed, beside the GPS's
        (channel_id(1004), [3.0] * 8 + [4.0] * 8),
        (channel_id(10024), ramp(4100, 40)),
        (channel_id(1033, position=1), ramp(0, 90)),
        (channel_id(1033, position=2), ramp(0, 150)),
        (channel_id(5000, number=1), ramp(1, 0.1)),
        (channel_id(5000, number=2), ramp(2, 0.1)),
        (channel_id(5000, number=3), ramp(3, 0.1)),
        (channel_id(29001), ramp(10, 1)),  # a type not known
        # Four of a type not known, at four positions not identified, as four wheels might be.
        (channel_id(29050, position=3), ramp(30, 1)),
        (channel_id(29050, position=4), ramp(40, 1)),
        (channel_id(29050, position=5), ramp(50, 1)),
        (channel_id(29050, position=6), ramp(60, 1)),
        # A type that is known, at a position that is not.
        (channel_id(10026, position=3), ramp(70, 1)),
    ]
    obd = [
        (channel_id(10024), ramp(4110, 40)),  # a second RPM
        (channel_id(10025), ramp(0, 5)),
        (channel_id(10026), ramp(80, 0.2)),
        (channel_id(29002, number=2), ramp(20, 1)),
    ]
    other = [(channel_id(10066), ramp(95, 0.2)), (channel_id(29003), ramp(5, 1))]
    members = descriptions(devices)
    for channel, values in can:
        members += vehicle(12, 200, channel, values)
    members += gps()
    for channel, values in obd:
        members += vehicle(5, 201, channel, values)
    for channel, values in other:
        members += vehicle(7, 202, channel, values)
    return members


def resumed():
    devices = [
        {"id": 100, "model": 121, "type": 1}, {"id": 101, "model": 121, "type": 2},
        {"id": 200, "model": 404, "type": 12},
    ]
    half_hour = 30 * 60 * 1000
    # (folder, when it began, GPS samples, whether the car's devices were logging too)
    recordings = [("", START, 120, True), ("resume_1/", START + half_hour, 10, False),
                  ("resume_2/", START + 2 * half_hour, 120, True)]

    def recording(folder, start, count, car):
        """25 positions a second at 30 m/s, north from the same place each time."""
        steps = range(count)
        gps_prefix = folder + "channel_1_100_0_"
        members = [
            (gps_prefix + "1_1", int64s([start + 40 * i for i in steps])),
            (gps_prefix + "2_1", int64s([1200 * i for i in steps])),
            (gps_prefix + "3_1", int32s([v for i in steps for v in (228966150 + 65 * i, -734724000)])),
            (gps_prefix + "4_0", int32s([30000] * count)),
        ]
        if not car:
            return members
        # The accelerometer has one more record than the GPS, and so ends the recording.
        members += [
            (folder + "channel_2_101_0_1_1", int64s([start + 40 * i for i in range(count + 1)])),
            (folder + "channel_2_101_0_9_0", int32s([4000 * math.sin(i / 6) for i in range(count + 1)])),
        ]
        rpm = channel_id(10024)
        revs = [4100.0 + 40 * i for i in range(count * 2 // 5)]
        members += [
            (folder + "channel_12_200_%d_1_1" % rpm, int64s([start + 100 * i for i in range(len(revs))])),
            (folder + "channel_12_200_%d_2_1" % rpm, int64s([3000 * i for i in range(len(revs))])),
            (folder + "channel2_12_200_%d_%d_3" % (rpm, rpm), packed("d", revs)),
        ]
        return members

    def fragment(start, count, car):
        return {
            "version": 1, "firstTimestamp": start, "latestTimestamp": start + 40 * (count if car else count - 1),
            "lengthDistance": 1200 * (count - 1), "primaryGpsDeviceIndex": 100, "imuAccDevice": 101,
            "devices": {"items": devices},
        }

    def laps(first, resume, start):
        """Two laps of 1.6 s from the first crossing of the line, and the one the stop cut short."""
        crossings = [start + 800, start + 2400, start + 4000]
        timed = [
            {"number": first + i, "sessionResume": resume, "startTimestamp": crossings[i],
             "finishTimestamp": crossings[i + 1], "isInvalid": False}
            for i in range(2)
        ]
        return timed + [
            {"number": first + 2, "sessionResume": resume, "startTimestamp": crossings[2], "isInvalid": True}]

    last = recordings[-1]
    session = {
        "version": 1, "trackId": 301, "trackName": "Synthetic", "firstTimestamp": START,
        "latestTimestamp": last[1] + 40 * last[2], "lengthDistance": sum(1200 * (r[2] - 1) for r in recordings),
        "lengthTime": sum(40 * (r[2] if r[3] else r[2] - 1) for r in recordings), "bestLaptime": 1600,
        "optimalLaptime": 1600, "lapCount": 6, "firstPositionLatitude": 228966150,
        "firstPositionLongitude": -734724000, "laps": laps(1, 0, START) + laps(4, 2, last[1]),
    }
    members = [
        ("session.json", json.dumps(session).encode()),
        ("trackId.json", json.dumps({"id": 301}).encode()),
    ]
    for folder, start, count, car in recordings:
        members.append((folder + "sessionfragment.json", json.dumps(fragment(start, count, car)).encode()))
        members += recording(folder, start, count, car)
    return members


class Oval:
    """A 300 m stadium: two 75 m straights and two half circles, the line in the middle of the first."""

    straight = 75.0
    radius = 75.0 / math.pi
    length = 300.0
    latitude, longitude = 38.161025, -122.454

    @classmethod
    def metres(cls, along):
        """Where the car is `along` metres past the line, and the way it is heading, in degrees."""
        along %= cls.length
        half = cls.straight / 2
        if along < half:
            return along, 0.0, 90.0
        along -= half
        if along < cls.straight:
            angle = along / cls.radius
            return half + cls.radius * math.sin(angle), -cls.radius * (1 - math.cos(angle)), 90 + math.degrees(angle)
        along -= cls.straight
        if along < cls.straight:
            return half - along, -2 * cls.radius, 270.0
        along -= cls.straight
        if along < cls.straight:
            angle = along / cls.radius
            return (-half - cls.radius * math.sin(angle), -2 * cls.radius + cls.radius * (1 - math.cos(angle)),
                    (270 + math.degrees(angle)) % 360)
        return along - cls.straight - half, 0.0, 90.0

    @classmethod
    def position(cls, along):
        """The same place as RaceChrono writes it: minutes of arc × 100,000, latitude then longitude."""
        east, north, heading = cls.metres(along)
        latitude = cls.latitude + north / 111_320
        longitude = cls.longitude + east / (111_320 * math.cos(math.radians(cls.latitude)))
        return round(latitude * 6_000_000), round(longitude * 6_000_000), heading


def resumed_day():
    """See the top of the file. Times are milliseconds; the GPS reads ten times a second."""
    # What each recording is: the milliseconds between it and the one before, the laps the file
    # timed in it, which of those were marked invalid, and how long the car went on after the last
    # crossing before the session was stopped. The third has no lap: 11.5 s without moving far.
    outings = [
        (0, [12000, 10750, 10300, 10100, 10350, 11450, 20500, 13000], {6}, 4500),
        (25 * 60_000, [11750, 10450, 10150, 9950, 9900, 10400, 10200, 11200], set(), 3500),
        (45 * 60_000, None, set(), 0),
        (20_000, [12550, 10500, 10050, 10250, 10000, 10150], set(), 4000),
        (35 * 60_000, [10600, 9950, 9850, 9800, 9750, 13650], {5}, 3000),
    ]
    out_lap = 8200  # from the pit lane to the first crossing of the line, at 20 m/s
    devices = [
        {"id": 100, "model": 208, "type": 5}, {"id": 200, "model": 121, "type": 1},
        {"id": 201, "model": 121, "type": 2}, {"id": 202, "model": 121, "type": 3},
    ]
    # The reader's channels: the car's speed, engine speed at position 1, two of a type at two
    # positions and the first of a numbered type. Channel 1 has times and no readings at all.
    reader = [4, channel_id(10024, position=1), channel_id(1013, position=3), channel_id(1013, position=4),
              channel_id(1037, number=1)]

    def drive(laps, after):
        """How many metres past the line the car is at a millisecond of a recording, and its speed."""
        if laps is None:
            legs, first = [(11_500, 0.25)], -170.0
        else:
            legs, first = [(out_lap, 20.0)] + [(lap, Oval.length / (lap / 1000)) for lap in laps], -164.0
            legs.append((after, 22.0))

        def at(time):
            along, began = first, 0
            for position, (duration, speed) in enumerate(legs):
                if time < began + duration or position == len(legs) - 1:
                    return along + speed * (time - began) / 1000, speed
                along += speed * duration / 1000
                began += duration
            raise AssertionError("a recording has a leg")

        return at, sum(duration for duration, _ in legs)

    members, laps, fragments = [], [], []
    start, number, metres_driven, time_driven = START, 1, 0, 0
    for index, (gap, timed, invalid, after) in enumerate(outings):
        folder = "resume_%d/" % index if index else ""
        start += gap
        at, length = drive(timed, after)
        count = length // 100 + 1
        times = [100 * i for i in range(count)]
        where = [at(time) for time in times]
        # Distance counts from zero in every recording, in millimetres.
        travelled = [round((along - where[0][0]) * 1000) for along, _ in where]
        places = [Oval.position(along) for along, _ in where]
        gps_prefix = folder + "channel_1_200_0_"
        members += [
            (gps_prefix + "1_1", int64s([start + time for time in times])),
            (gps_prefix + "2_1", int64s(travelled)),
            (gps_prefix + "3_1", int32s([v for latitude, longitude, _ in places for v in (latitude, longitude)])),
            (gps_prefix + "4_0", int32s([speed * 1000 for _, speed in where])),
            (gps_prefix + "5_0", int32s([12000] * count)),
            (gps_prefix + "6_0", int32s([heading * 1000 for _, _, heading in places])),
            (gps_prefix + "46_0", int32s([92000] * count)),
            (gps_prefix + "30002_0", int32s([13] * count)),
            (gps_prefix + "30003_0", int32s([3] * count)),
            (gps_prefix + "30007_0", int32s([400] * count)),
        ]
        # The accelerometer and the gyro write one record more than the GPS, and so end the recording.
        clock = int64s([start + 100 * i for i in range(count + 1)])
        for kind, device, channels in ((2, 201, (9, 10, 11)), (3, 202, (12, 13, 14))):
            prefix = folder + "channel_%d_%d_0_" % (kind, device)
            members.append((prefix + "1_1", clock))
            for offset, channel in enumerate(channels):
                members.append(
                    (prefix + "%d_0" % channel,
                     int32s([900 * math.sin(i / (7 + offset)) for i in range(count + 1)])))
            if timed is None:
                # Only the recording in the paddock has these: the GPS's distance on this clock (#789).
                members.append((prefix + "2_1", int64s(travelled + travelled[-1:])))
        if timed is not None:
            ticks = range(length // 500 + 1)
            sparse = int64s([start + 500 * i for i in ticks])
            driven = int64s([travelled[min(5 * i, count - 1)] for i in ticks])
            members += [(folder + "channel_5_100_1_1_1", sparse), (folder + "channel_5_100_1_2_1", driven)]
            for position, channel in enumerate(reader):
                speeds = [where[min(5 * i, count - 1)][1] for i in ticks]
                values = [speed * (1.0, 130.0, 1.01, 0.99, 0.5)[position] for speed in speeds]
                members += [
                    (folder + "channel_5_100_%d_1_1" % channel, sparse),
                    (folder + "channel_5_100_%d_2_1" % channel, driven),
                    (folder + "channel2_5_100_%d_%d_3" % (channel, channel), packed("d", values)),
                ]

        crossing, marked = start + out_lap, []
        for position, lap in enumerate(timed or []):
            laps.append({
                "number": number, "sessionResume": index, "startTimestamp": crossing,
                "finishTimestamp": crossing + lap, "isInvalid": position in invalid})
            if position in invalid:
                marked.append(crossing + lap // 2)
            crossing += lap
            number += 1
        if timed is not None:
            # The lap the stop cut short: begun, never finished, and so invalid.
            laps.append({"number": number, "sessionResume": index, "startTimestamp": crossing, "isInvalid": True})
            marked.append(crossing + after // 2)
            number += 1

        fragment = {
            "version": 1, "primaryGpsDeviceIndex": 200, "lengthDistance": travelled[-1], "lengthTime": length,
            "firstTimestamp": start, "latestTimestamp": start + 100 * count, "storageUsage": 1_000_000 * count,
            "devices2": [{"version": 2, "selector": device} for device in devices], "devices": {"items": devices},
            "imuUseForCalcEx": timed is not None,
        }
        if timed is not None:
            fragment.update({
                "invalidLapTimestamps": marked, "imuAccDevice": 201, "imuGyroDevice": 202,
                "videos": [{
                    "videoChannelId": 0, "filename": "outing-%d.mp4" % index, "needsResolving": False,
                    "createdTimestamp": start + 1000, "startTimestamp": start + 1000, "rotation": 0,
                    "extraRotation": 0, "fileSize": 1_000_000, "duration": length - 1000, "targetFileSize": 0}],
            })
        fragments.append((folder, fragment))
        metres_driven += travelled[-1]
        time_driven += length
        start += 100 * count

    finished = [lap["finishTimestamp"] - lap["startTimestamp"] for lap in laps
                if "finishTimestamp" in lap and not lap["isInvalid"]]
    first_place = Oval.position(-164.0)
    session = {
        "version": 1, "firstPositionLatitude": first_place[0], "firstPositionLongitude": first_place[1],
        "firstPositionReverseGeocoding": "Synthetic", "firstPositionReverseGeocodingTries": 1, "trackId": 301,
        "trackName": "Synthetic", "timeCreated": START - 60_000, "bestLaptime": min(finished),
        "optimalLaptime": min(finished) - 120, "lapCount": len(laps) - 1, "lengthDistance": metres_driven,
        "lengthTime": time_driven, "firstTimestamp": START, "latestTimestamp": start,
        "storageUsage": 1_000_000_000, "laps": laps,
    }
    described = [
        ("session.json", json.dumps(session).encode()),
        ("trackId.json", json.dumps({"id": 301}).encode()),
    ]
    described += [(folder + "sessionfragment.json", json.dumps(fragment).encode()) for folder, fragment in fragments]
    return described + members


write(os.path.join(FIXTURES, "session.rcz"), session())
write(os.path.join(FIXTURES, ".archives", "named-channels.rcz"), named_channels())
write(os.path.join(FIXTURES, ".archives", "resumed.rcz"), resumed())
write(os.path.join(FIXTURES, ".archives", "resumed-day.rcz"), resumed_day())
