# Supported data formats

Importers live in `Sources/Importers`. Each implements `TelemetryImporter`, reports a confidence
for a file from a cheap sniff of its first 8 KB, and produces a `RawTable` whose columns carry
suggested channel roles. `SessionBuilder` turns that into a `TelemetrySession` (canonical units,
derived speed/heading/distance from GPS when absent, laps).

Run `onboard probe <file>` to see how a file is interpreted.

## RaceRender CSV (`racerender-csv`)

RaceRender's native format, also written by TrackAddict and several loggers.

- Optional first line `# RaceRender Data` (detection is *certain* when present). Other `#` lines
  are comments.
- `# Lap N: hh:mm:ss.nn` tags mark the **end** of lap N. Lap 0 starts at the beginning of the file.
- `Time` column required, in seconds or `hh:mm:ss.nn`. Rows must be chronological; duplicate or
  backwards times are dropped.
- Recognised columns: `Latitude`, `Longitude`, `Altitude`, `GPS_Update`, `GPS_Delay`, `X`
  (longitudinal G), `Y` (lateral G), `MPH` / `KPH` / `Speed` (m/s), `Heading`, `Lap`, `RPM`,
  `Gear` (0 = neutral, -1 = reverse, -99 = park), `Accuracy`, `Throttle`, `Brake`, `OBD_Update`.
- A ` *OBD` suffix marks OBD-sourced columns (role `obd:<name>`); any other column becomes
  `aux:<name>`.
- Comma, semicolon or tab delimited; UTF-8 BOM and European decimal commas tolerated.

## RaceChrono / RaceChrono Pro CSV (`racechrono-csv`)

CSV v3 as exported by RaceChrono Pro 7.3+ (v2 files are read on a best-effort basis). The same
session exported as v2, as v3 and as `.rcz` is one session in the logbook, whichever is added
first (`docs/logbook.md`, "One drive, two files").

```
This file is created using RaceChrono Pro v9.1.3 ( http://racechrono.com/ ).
Format,3
Session title,"…"
Session type,Lap timing
Track name,"…"
Driver name,…
Created,31/12/2025,02:54
Note,…

timestamp,fragment_id,lap_number,elapsed_time,distance_traveled,altitude,bearing,…,speed,…,rpm,…
unix time,,,s,m,m,deg,…,m/s,…,rpm,…
,,,,,100: gps,100: gps,100: gps,…,calc,…,200: obd,…
1767150797.44,0,8,1149.08,17834.748,1.1,322.56,…
```

- Preamble `Key,Value` lines become session metadata (title, track, driver, created date, note).
  The `Created` line is UTC, like the `unix time` column (#409): a session exported at 16:36
  Pacific says `Created,23/08/2026,23:35`. Earlier builds read it in the Mac's time zone, which
  dated a session hours late; the session's own time axis was always right.
- The header row starts with `timestamp`; a units row and a data-source row follow.
- Times are unix seconds and are kept as-is. Duplicate rows (RaceChrono emits them) are dropped.
- Column names repeat across sources (`speed` from GPS, calc and the vehicle). The first
  occurrence keeps the role; later ones become `aux:<name> (<source>)`, except vehicle columns,
  which become `canbus:<name>` for a `200: canbus` source and `obd:<name>` for `200: obd`. The
  two are kept apart because a CAN log carries far more than OBD-II exposes. Videos saved
  before CAN had its own role name those channels `obd:`; that name still resolves.
- `lap_number` transitions define laps. The column is blank until the car first crosses the line,
  so the lap that starts there — lap 1 — is a whole lap, and what was driven before it (the
  out-lap) is no lap at all (#477; it used to be read as partial because it is numbered 1, not
  0). A lap column that is numbered from the file's first row starts mid-lap, and that first run
  is partial unless it is lap 0. The last run is always partial.
- `fragment_id` (**Session fragment #** in format 2) counts the recordings of a session that was
  stopped and resumed (#1004), and where it changes a recording ended. Such a file has the laps its
  `.rcz` archive has (below): the lap being driven at a stop ends with its recording, unfinished, and
  the next begins at the first crossing of the line after the resume, whole. What the lap column has
  after a resume is not known, since no real export of a resumed session has been seen. These read alike:
  blank until the line is crossed, or still the number of the lap the stop cut short from the
  recording's first row (the way back to the line is no lap); and at the line the next number, the
  number of the lap cut short again, or 1 again. Laps are looked up by number, so a recording that begins
  with a number already given is counted on from the last one, and its laps then have other numbers than
  the column. The channel *Lap* keeps the column's: an object or a script that reads it can show another
  number than the lap list, the timer and the lap lines do. If it has a new number from the recording's
  first row, that run began with the recording and is partial. One way cannot be read right: the number of the lap cut short both on the way back and
  for the lap after it, as nothing then says where the line was crossed; neither is listed.
  Laps timed from a start/finish line, and runs, stay within a recording too. Before,
  `fragment_id` was a channel and nothing more, so the lap at a stop ran on through the paddock and
  the out-lap; as the longest lap by distance it could be the only one counted whole. A project saved
  then keeps that reading (`legacyLapsAcrossStops`, `docs/project-format.md`).
  `Tests/Fixtures/.resumed/racechrono-v3-resumed.csv` is invented.
- Blank cells (common for vehicle channels) are skipped, so channels may have fewer samples than rows.

## GPX (`gpx`)

GPX 1.0/1.1 tracks.

- `trkpt` elements give latitude/longitude; `ele` and `time` are optional. Points without a
  timestamp are dropped; times are seconds relative to the first timestamped point.
- Numeric leaves inside `<extensions>` become channels. `speed` → speed, `course`/`heading`/
  `bearing` → heading, `hr` → heart rate, `cad` → cadence, `power`, `atemp`/`temp` → temperature.
- Speed, heading and cumulative distance are derived from position when the file has none.
- When the session has laps and distance, two more channels are derived for every object to use:
  `lapDelta` (seconds behind (+) or ahead of (−) the session's best lap at the same distance into
  the lap) and `speedDelta` (speed minus the best lap's speed at that spot, shown in the object's
  speed unit), and `projectedLap` (the best lap's time plus `lapDelta`: what the lap will come to
  at the best lap's pace from here). The best lap is the quickest *full* lap: a lap shorter than 90 % of the longest
  complete lap (an out, in or pit-lane fragment) is treated as partial everywhere.
- The first `<trk><name>` is used as the session title.

## TCX (`tcx`)

Garmin Training Center XML. Trackpoints give position, altitude, distance, heart rate, cadence
and the `Speed`/`Watts` extensions; each `<Lap StartTime>` becomes a lap boundary. Times are
relative to the first trackpoint.

## NMEA 0183 (`nmea`)

Plain sentence logs (`$GPRMC`, `$GPGGA`, `$GPGLL`, also `$GN…`/`$GL…`). Fixes are merged by
their UTC time; RMC supplies speed (knots → m/s), course and the date; GGA supplies altitude, fix
quality, satellites and HDOP; void (`V`) sentences are skipped; midnight rollover is handled.

## Racelogic VBO (`vbo`)

`[header]` (or `[column names]`) lists the channels; `[data]` rows are space separated. Time is
`hhmmss.ss`; `lat`/`long` are in minutes with west positive (VBO convention) and are converted to
signed degrees. Known channels: sats, heading, height, lapnumber, rpm, throttle, brake, gear,
distance, latacc/longacc.

A file states its units in two places, and both are easy to get wrong:

- **`[channel units]` is right-aligned with `[header]`.** It carries one line per *extra* channel
  and none for the leading GPS ones, so a 35-channel VBVDHD2 log lists 25 units and they belong to
  the last 25. Aligning from the top gives every CAN channel its neighbour's unit — bar for a
  temperature, rpm for a pressure — which is worse than no unit at all, because it looks right.
  Verified against two unrelated real files (35 channels/25 units and 15/4). The section may also
  be present and empty.
- **The `[header]` name carries the unit where `[column names]` does not**: `velocity kmh`,
  `velocity knots`, `vertical velocity m/s`, `yaw rate deg/s` all collapse to one word in
  `[column names]`. `velocity` alone still means km/h, the VBO default, but reading a knots file
  as km/h is wrong by a factor of 1.852 and silent.

`(null)` is how the format writes "no unit": it means the file declares nothing, so the importer's
own reading of the name stands. A declared unit otherwise beats the name-based guess — a Video
VBOX `Brake` channel is often a pressure in psi, not the percentage the name suggests.

`[laptiming]` carries the only start/finish and sector geometry in any format surveyed — every
other one records lap *times*, or a single point at best. A line reads:

```
Start        +7339.870600 +2372.308780 +7339.871030 +2372.314290 ¬  Start / Finish
```

`Start`, `Split` (a sector boundary) or `Finish` (the end of a point-to-point run), then two gate
endpoints, then the label after a `¬`. A file with a `Start` and no lap number is timed by that
gate, in a video and in the Logbook (#934); in the Logbook only when a whole lap was driven from it,
else by the circuit's line. A video takes its sectors from the `Split` gates. A file added to the
Logbook does not: its sectors are the circuit's. A session that came to the Logbook from a video has
the sectors of that video, and so may have those of the gates. **Longitude comes first, then
latitude** — the opposite order to `[data]`, whose `[column names]` reads `lat long`. Settled
against two real VBVDHD2 logs: the session sits at 39.537 N, 122.332 W, and 7339.87 minutes is
122.331°, which can only be the longitude. Descriptions of the format elsewhere say "lat/long pairs"
and are wrong. Both are in minutes with west positive, as the data section is.

A gate gives the lap detector a centre and a half-width — half the line's own length, which is
better than the 25 m it otherwise assumes. It gives no heading: a gate says where the line is and
not which way the car crosses it, and the two perpendiculars fit equally, so any direction is
accepted rather than a guess being invented.

A `Finish` gate is the end of a point-to-point course, so a file that carries one is timed in runs
from its `Start` to its `Finish` (#552) — unless its start gate is labelled as the finish too
(`Start / Finish`), which says the course is a circuit whatever else the file lists. There a line with no heading takes the direction the car
first crossed it in: a hill climb's drive back down would otherwise cross the finish and then the
start, and be taken for a run of its own. `Tests/Fixtures/.runs/autocross.vbo` is synthetic: three runs
of an autocross, one a DNF (`Scripts/make-runs-fixture.py`).

Sections the importer still does not read: `[avi]` (the video file this log accompanies) and
`[comments]` (device type, serial, firmware, log rate).

Real logger files are not committed — provenance is third-party. `Tests/Fixtures/vbox-canbus.vbo`
is synthetic and reproduces the shapes above; the tests in `VBOSampleTests` run against real files
when `ONBOARD_SAMPLES_DIR` points at a folder containing `vbo/`, and skip otherwise.

## RaceChrono archive (`racechrono-rcz`)

A zip. `session.json` carries the track name, RaceChrono's own track id, the best and optimal lap
times, and a lap list with each lap's `isInvalid` flag; `sessionfragment.json` says which device
produced which streams (type 1 GPS, 2 accelerometer, 3 gyro, 12 CAN bus).

Each lap in that list has a `startTimestamp` and a `finishTimestamp` of its own, and laps are read
from both (#477). The first lap starts at the first crossing of the line, some way into the log;
the out-lap before it is no lap of the logger's. Read from the finishes alone, the first lap ran
from the start of the log and swallowed the out-lap. A lap still being driven when the log stopped
has no finish, and closes the session as a partial lap. The archive and the CSV export of one
session now give the same laps.

**A session that was stopped and resumed is still one archive (#1002).** What is described here is
its first recording, at the top of the zip. Each later one is in a folder of its own — `resume_1/`,
`resume_2/`, … — holding the same channel members under the same names and a `sessionfragment.json`
of its own (that recording's devices, first and last timestamp, distance and video). Every
recording is read, in the order they were made, as one session. That is the order of their first
timestamps, which in every archive seen is the order of their numbers (`resume_10/` after
`resume_9/`, and a number may be missing):

- timestamps are the logger's clock in every recording, so each lands where it was recorded and
  the table has nothing for the time between them; `RawTable.recordings` says where each began and
  ended;
- the GPS device's distance starts from zero in each recording — `session.json`'s `lengthDistance`
  is the sum of the fragments' own — so each is carried on from where the one before ended, and one
  that already carries on is left alone;
- a device that logged in some recordings and not in others is one column with what it has, and a
  later recording's `sessionfragment.json` says which device is of which type there;
- `session.json` lists the laps of them all, each with the `sessionResume` it was driven in. The
  lap being driven when the session was stopped has a start and no finish: an earlier recording's
  ends where its recording did, as an unfinished lap, and the last one's closes the session as it
  always has. A lap whose finish is not in the recording it began in is unfinished too — nothing is
  timed across the paddock. A recording can be seconds long with no laps and no vehicle channels:
  its folder lists the car's reader all the same, and may have members the others do not. In the archive
  this was reported with, the laps are numbered through the day; a recording whose laps begin with a number
  already given is counted on from the last, as in the CSV above (#1004);
- laps timed from a start/finish line, and the runs of a point-to-point course, are timed within
  each recording too (`LapDetector.laps(from:…recordings:)`, `RunDetector`). The lap being driven
  at a stop ends there, unfinished; the driving before the first crossing of a later recording is
  no lap, as it is none in the file's own list; and the step from where one recording stopped to
  where the next began crosses no line. Timed across the stops, the lap each stop cut short took
  in the paddock and the out-lap, and being the longest of the day made every real lap a short one.

Before, only the members at the top were read, so the later laps were listed with no samples under
them and every one was partial. A project saved then keeps that reading (`legacyFirstRecordingOnly`,
`docs/project-format.md`). `Tests/Fixtures/.archives/resumed.rcz` is synthetic: three recordings, the
middle one a third of a second from the GPS alone. `.archives/resumed-day.rcz` is a whole day laid
out as the archive this was reported with: five recordings, 32 laps, the quickest in the last
outing. `RCZResumedReferenceTests` runs the same checks on every real archive of a resumed session
under `ONBOARD_SAMPLES_DIR`, each against its own `session.json`.

Channel members are named `channel_<deviceType>_<deviceId>_<canId>_<channelId>_<kind>`.

- **GPS and IMU devices** write one file per channel, all with the same record count. Channel 1 is
  that device's time axis as `int64` milliseconds; channel 2 is distance travelled in millimetres
  (also `int64` — reading it as `int32` truncates it and makes every lap delta nonsense); channel
  3 is position, an `int32` pair over **6,000,000** — degrees × 60 × 10⁵, minutes rather than the
  1e7 most formats use. Only the GPS device's distance is read: the accelerometer's and the gyro's
  are the GPS distance again, interpolated to their own clocks (on every real archive tried they
  agree to the millimetre), and each once became another column called `distance` (#789).
  Everything else is an `int32` scalar over a fixed power of ten: speed,
  altitude, heading, accuracy and battery over 1000, accelerometer over 10 000, gyro over 1000,
  satellites and fix type unscaled.
- **CAN channels** are logged at their own rates, so each has three members: `…_1_1` its
  timestamps, `…_2_1` the distance at each sample, and `channel2_…_3` the values as `float64`.
  The distance member only repeats the GPS device's and is ignored.

The archive holds **no names**, but the `<canId>` of a vehicle channel is RaceChrono's own number for
it, the same whichever device it came from, and is three fields in one (#921;
`RaceChronoChannelID`):

| Bits | Field | Meaning |
|---|---|---|
| 0–14 | type | what is measured (the table below) |
| 15–19 | position | 0 nowhere in particular, 1 rear, 2 front; other values occur and are not identified |
| 20 and up | number | which of several alike, 0 when there is one |

A vehicle channel of a known type gets the name RaceChrono's CSV v3 export gives it: the type's name,
then `_rear` or `_front`, then `_<number>`. Type 1033 at position 2 is `brake_pressure_front`; type
5000 with number 3 is `analog_3`. The value is stored in the CSV's own unit, so nothing is scaled.

| Type | CSV name | Unit |
|---|---|---|
| 4 | `speed` | m/s |
| 1001 | `steering_angle` | deg |
| 1002 | `brake_pos` | % |
| 1004 | `gear` | |
| 1033 | `brake_pressure` | kPa |
| 5000 | `analog` | |
| 10024 | `rpm` | rpm |
| 10025 | `throttle_pos` | % |
| 10026 | `coolant_temp` | °C |
| 10029 | `intake_temp` | °C |
| 10031 | `air_temp` | °C |
| 10040 | `vehicle_standards` | (the least certain: matched as a constant only) |
| 10065 | `relative_throttle_pos` | % |
| 10066 | `engine_oil_temp` | °C |

The device type says where a channel came from: **12 is a CAN bus**, whose columns have the source
`canbus`, and **5 is OBD-II**, whose columns have the source `obd` — as the CSV's source row has
them. A named channel is read exactly as the CSV importer reads the column of that name and source,
so the two files of one session offer the same columns and fill the same attributes. As in the CSV, a
name can repeat (`speed` from the GPS and from the car, `rpm` from CAN and from OBD-II); the logger's
own devices come first, so `speed` means the GPS's. A known type from any other device type gets its
name and fills no attribute by itself.

A type that is not in the table, or a known one at a position other than 0, 1 or 2, keeps its number:
`canbus:<id>`, or `obd:<id>` from an OBD-II device, and the user says what it is in the attribute
table. The *From* menu says what the number holds when it holds more than a type — *type 29033,
front*. The data file's inspector counts the numbered channels above **Map Attributes…** and says
that RaceChrono's CSV export of the same session carries the names (#657; `UnnamedChannels`).

**To add a type**, export a session that recorded it both ways, import the two, and find the CSV
column whose values are the numbered channel's at the same times; check that it is the only one, and
on more than one session when the channel barely moves. Add it to `RaceChronoChannelTypes` and to
this table; `RCZReferenceTests` then holds the name to the CSV's values. Never add one from its range
alone. A video saved before a type was known would find its channel renamed, so a type added after
#921 needs a schema step as that one did (`legacyNumberedChannels`, `docs/project-format.md`).

The accelerometer's three channels come in as `x_acc`, `y_acc` and `z_acc`, the
device's own axes: the archive does not say how the logger was mounted, so neither lateral nor
longitudinal G is derived from them, and the same notice says to map two of them until both are
mapped. The attribute window offers the likeliest axis for each first, read against the GPS's
acceleration, and reads one that follows the car the other way round reversed (#817). Every device samples on its own clock, so the table's time
axis is the union of all of them and each channel keeps the times it was really recorded at.

Scales were derived by importing one session both ways and matching the archive against the CSV
export; `RCZReferenceTests` keeps that comparison as a test.

## Generic CSV (`generic-csv`)

For apps without a dedicated importer. The header is the first row with at least three fields and a
time-like column; a units row after it is skipped. Time may be unix seconds, relative seconds or
`hh:mm:ss.nn`. Column names are matched against app profiles when a signature is present (Harry's
LapTimer, AIM, MoTeC i2) and otherwise fuzzily (`lat`, `lon`, `speed`/`mph`/`kph`, `heading`/
`course`, `alt`, `lap`, `rpm`, `gear`, `throttle`, `brake`, `lateral g`, `long g`, `dist`), with a
trailing `(unit)` respected. Everything unmatched becomes an aux channel. Fix mistakes with the
channel mapping in the inspector (`roleOverrides` / `unitOverrides` in the video's file).

## Processing options

Every data input can be post-processed (`docs/project-format.md`, `DataInputSettings`):

- **Channel mapping**: `roleOverrides` (column → role) and `unitOverrides` (column → unit text).
- **Resampling** to a fixed rate and **smoothing** (centred moving average; headings are averaged
  as unit vectors; step channels such as gear and lap are left alone).
- **Calculated fields**: `name = expression`, e.g. `kph = speed * 3.6`,
  `hard_brake = if(brake > 50, 1, 0)`, `delta = [aux:Oil temp] - obd:Coolant`. Operators
  `+ - * / %`, comparisons, `&& || !`, functions `abs sqrt floor ceil round min max pow clamp if`.
- **Lap detection** from a start/finish line (latitude, longitude, optional heading, half-width,
  heading tolerance, warm-up crossings to ignore) with sub-sample crossing times. On a real
  RaceChrono session this reproduces the app's own lap times to within about 10 ms.

## GoPro GPMF (embedded telemetry)

GoPro recordings carry a `gpmd` metadata track (GPMF) with GPS, accelerometer, gyroscope and
camera sensor streams. AVFoundation does not expose it, so `GPMFKit` reads the MP4 sample tables
directly and parses the KLV payloads. HERO11 and later write `GPS9` (position, altitude, 2D/3D
speed, UTC days and seconds, DOP, fix) at 10 Hz; samples without a fix keep their time but carry no
position. Rows without a full fix — a 2D fix, no fix, or a DOP above `maximumDOP` (10) — are
reported beside the table as stretches (`RawTable.withoutFix`, #753): a 2D fix's speed and position
stay in the channels as they always were; the Logbook's top speed, lap speeds and a distance
worked out from the positions leave them out, and so does the speed a video made since #780
shows (bridged across a short stretch, no reading across a long one). `GPS5` (HERO10 and before) has no fix per
row, so a recording that writes it reports none. The accelerometer and gyro (`ACCL`, `GYRO`, 200 Hz) become `aux:accel_x/y/z` in G and
`aux:gyro_x/y/z` in rad/s, axes re-ordered by the stream's `ORIN` string.

HERO8 and later also write `CORI` (camera orientation) and `IORI` (the orientation of the picture
the camera kept, relative to its body — identity unless HyperSmooth ran) as one quaternion
(w, x, y, z, ÷ 32767) per frame, relative to the start of the recording and continuous across
chapters. Stabilisation (#262) reads them, and from the recording's settings in `moov/udta/GPMF`
takes `EISE` (HyperSmooth on or off) and the lens's magnification at the centre: `POLY`'s
angle-to-radius slope × `ZMPL` across half the frame height (0.744 frame heights per radian on a
HERO13's Large FOV, within 10 % of what the picture's own motion measures). Measured on a HERO13,
the turn between two frames' orientations `a` and `b` in the camera's frame is `a · b⁻¹`; its x
component moves the recorded picture up and down, y left and right, z rolls it. There is one
sample per frame, and sample *k* is taken as frame *k*'s: their `STMP` times count from the start of
the recording (a second chapter's begin at 768.8 s although its frames begin at 0), and measured
against the frames themselves the samples fall within a third of a frame of their own.

Times are seconds from the start of the clip, so a data input made from the clip itself needs
no sync (the app's **Use Embedded GPS** button creates one with the clip's sync). The first GPS
fix gives the recording's wall-clock start (`createdAt`), which other loggers can be synced to.
CLI: `onboard probe GX010037.MP4`; importer id `gopro-gpmf`.

## Garmin FIT

`record` messages supply position (semicircles → degrees), altitude, speed (enhanced when
present), distance, heart rate, cadence, power and temperature; `lap` messages become lap markers.
Both byte orders, compressed-timestamp headers and developer fields (skipped) are handled. Times
are seconds from the first record and `createdAt` is the absolute start (FIT epoch 1989-12-31).
Importer id `fit`.

## Timestamp auto-sync

When a data file has a clock (epoch timestamps such as RaceChrono's, or a recorded start date such
as GPX, TCX, FIT, VBO and NMEA files) and the clip has one too (the GoPro GPS clock when the file
has GPMF, otherwise the container's creation time), the app aligns them automatically when the
data file is added, and **Auto-Sync from Timestamps** in the data inspector re-applies it. The
clip's own trim, offset and speed are honoured. Cameras whose clocks drift can still be nudged
with the sync wizard afterwards.

The GPS clock is preferred because container creation times are unreliable: on a HERO13 the
`creation_time` of a clip was 32 s later than the GPS clock at its first frame, and only the GPS
clock lines the clip up with a RaceChrono log recorded in the same car (median position
disagreement about 6 m, versus hundreds of metres with the creation time).

## DJI SRT (`dji-srt`)

DJI drones, the Osmo Action and Avata write a `.SRT` subtitle file next to each clip with one cue
per frame. Both layouts are read: `[latitude: …] [longitude: …] [rel_alt: … abs_alt: …]` blocks
(with `iso`, `shutter`, `fnum`) and the one-line `GPS (lon, lat, alt), D 12.3m, H 20.0m, H.S
5.2m/s` form. Times are the cue times (seconds from the first frame); the date stamped in the
first cue anchors the log to the clock, so timestamp auto-sync works and, because the log starts
with the clip, the clip's own recording start is taken from it ("DJI SRT clock"). Channels:
latitude, longitude, altitude, speed (horizontal, or derived from position), and `Height`,
`Home distance`, `ISO`, `Shutter`, `Aperture` as aux channels.

## Sidecar telemetry

When a clip is added, Onboard Studio looks for a telemetry file with the same name next to it
(`.srt`, `.fit`, `.gpx`, `.csv`, either case) and offers **Use Sidecar Data** in the clip
input's inspector; the new data input shares the clip's sync since such logs start with the
recording. Garmin VIRB cameras write a FIT file this way; DJI cameras an SRT. Sony cameras write a
`C0001M01.XML` sidecar whose `CreationDate` is used as the clip's clock for timestamp auto-sync.

## Motion auto-sync

**Auto-Sync by Motion** (data input inspector) and `onboard sync --video a.mp4 --data b.csv`
need no clocks at all. The clip's audio loudness (engine and wind noise, sampled at 10 Hz over
the whole clip; it decodes in seconds) is correlated against the log's speed, or its g-force
magnitude when there is no speed channel. When the clip is silent or the match is weak, the change
between clip frames (the fraction of a 64-pixel-wide thumbnail that moved, over the first three
minutes after the clip's start position) is tried as well and the better match wins. The best
correlation gives the data start position; the status line says, in a driver's words, which
signals matched and whether the match stands out clearly ("a good match") or should be checked
with Synchronize with Clip… (#759). A strong correlation is not enough to call a match good
(#860): the loudness of a clip is mostly the car parked or on track, and another session of the
same car at the same circuit lays that shape over it somewhere about as well as the clip's own
log. So the match takes a second look: both signals with their slow rise and fall taken out (20 s),
matched again, placements weighed as **Line Up with…** weighs them (#850). Only the clip's own
log lines up corner by corner at the same placement (within 2 s), clear of its best rival — the
best placement more than 20 s away — by a quarter of its rank; another session's best detail lies
elsewhere. A match is good when its correlation is strong (0.8), or moderate (0.5) and a quarter
clear of its rival, and the second look agrees. A clip about as long as its log has no placement
far enough from the match to be its rival; then a strong correlation and a second look that agrees
are enough, as there is nothing else to mistake it for.

Sound and movement alone cannot always tell two sessions of the same car at the same circuit apart:
they can sound alike lap for lap, and then the second look agrees with the wrong one too. So the
clocks are asked as well. When a file added to a video is matched this way because the clocks put
the clip outside the log, ten minutes or more apart (`MotionSync.defaultFarApart`):

- the clip's **GPS clock** (`TimestampSync.goProGPSClock`), which nobody sets, makes the status
  line ask whether the file is the clip's, and never call the match good;
- a clock someone sets (a file's creation time, a camera's own clock) is said to disagree beside the
  match's verdict, as it may simply be wrong — unless the Logbook keeps the clip as a clip of
  another session than the file's, when the status line asks too.

Each of these is a parameter (`MotionSync.Options`: `detailWindow`, `agreement`, `margin`;
`MotionSync.defaultFarApart`). The correlation itself is printed by `onboard sync`. On the HERO13 + RaceChrono reference session the audio match lands within 2 s of the
GPS-verified offset with a correlation of 0.9, whereas picture motion alone is unreliable on
dash-cam footage (people walking past a parked car change as many pixels as driving does), which is
why it is only the fallback. `onboard sync --dump signals.csv` writes the signals for inspection.

## Writing telemetry out (#563)

`TelemetryExport` (`Importers/TelemetryExport.swift`) writes a session, or one lap, as:

- **CSV** — `time (s)` from the start of what is written, `utc` (ISO 8601) when the session has an
  absolute clock, `lap`, then every channel as `name (unit)` in the session's order, a name
  repeated by another channel suffixed with its role (`[aux:speed]`). One row at every time any
  channel has a sample, the others read between their own samples. The app's derived channels
  (`lapDelta`, `speedDelta`, `projectedLap`, `gpsRate`) are left out. Read back by `generic-csv`.
- **GPX 1.1** — one `trk`, a `trkseg` per lap (and one each for before and after the laps), `ele`,
  `time` when the clock is known (never made up) and `<extensions><speed>` in m/s.
- **KML 2.2** — a `Placemark` with a clamped `LineString` per lap.
- **VBO** — `[header]`, `[laptiming]` with the session's start gate when it has one (longitude
  first, minutes, west positive, as read), `[column names]` `sats time lat long velocity heading
  height` plus `longacc`/`latacc` when recorded, and `[data]` rows: `008`, `hhmmss.ss` UTC (from the
  start of the session's day without a clock), minutes north-positive and west-positive, km/h.
  `File created on` only when the clock is known. CRLF line ends.

`onboard export-data <file> --format csv|gpx|kml|vbo [--lap N|best] [--out path]`.

## Track definition (`.onboardtrack`)

One JSON file per circuit and configuration in `~/Library/Application Support/OnboardStudio/Tracks`,
written by `TrackLibrary.write` with ISO 8601 dates and sorted keys, and the file **Export Track
Definition…** makes. Every key is optional on the way in:

| Key | What it is |
| --- | --- |
| `circuitID` | Wikidata id (`Q112563`); absent for a place that is not in the catalogue |
| `configuration` | The layout (#549); absent = the circuit's usual one |
| `name`, `latitude`, `longitude` | What it is called and where it is |
| `startFinish` | `{ latitude, longitude, headingDegrees, halfWidthMeters, headingToleranceDegrees, ignoreFirstCrossings }` |
| `sectors` | `{ mode, count, lines }`, `lines` as `startFinish` |
| `cornerLabels` | Names in driving order, from before names were pinned (#548) |
| `turnNames` | `[{ label, latitude, longitude, trace }]`, each pinned to its apex |
| `turnsSetByHand` | Whether `turnNames` is the circuit's list of turns rather than names for the ones found (#794) |
| `plan` | The driver's next-session plan (#330); left out of an exported file |
| `credit` | Who made a definition that ships with the app, and its licence (#584) |
| `edges` | Where the tarmac ends (#918), below; absent when nobody has measured it |
| `modified` | When it was last written |

Imported in the Logbook, a file is taken for the circuit and configuration it would be named for, whatever the case,
accents and punctuation of its `configuration`. With no `sectors` key it leaves the driver's as they are. One that asks for
more than 12 sectors, or has more than 11 gates, is refused, and edges that cannot be a circuit's are left out; both are said.
Its `credit` is added to the one there is, with `; ` between them.

The file is named for its circuit and configuration (`q112563.onboardtrack`), which is how it is found.
In the driver's folder, one with none of `startFinish`, `sectors`, `cornerLabels` and `turnNames` at a circuit the
app ships a definition of is laid over that definition: its `plan` and `edges` count, its `credit` is
beside the shipped one's, and the rest is the shipped file's.

`edges` is `{ left, right, source, uncertain, adjustedByHand, measured }`:

- `left` and `right` are `[{ latitude, longitude }]`, the edges to the left and right of the way the
  circuit is driven, in driving order, in degrees to 7 decimal places (about a centimetre). They are
  places in the world, not offsets from a lap. The two need not have the same number of points or
  begin at the same place.
- Each is a loop: the last point leads on to the first. **Two neighbouring points more than 50 m apart
  have a gap between them**, where the edge is not known, so a straight needs a point at least that
  often. Leave out a stretch you do not know; across one shorter than that the edge goes straight. On a course
  whose two edges both end more than 50 m from where they begin, there is no gap between its end and its start.
- `source` is `{ kind, detail }`: `kind` one of `aerialPhoto`, `edgeLaps`, `drawn` (a word a later build
  adds is kept as it is), `detail` free text such as `USGS NAIP, 2022`, for a photo under a licence the credit
  it asks for (`PNOA CC-BY 4.0 scne.es`). Edges the app measured say
  `aerialPhoto` and whose photo; ones drawn with none to begin from say `drawn` and the photo they were
  drawn over.
- **One side may be empty** (`[]`) when only the other is known: Replay estimates that side. Both empty is no
  edges.
- `uncertain` is `[{ side: left|right, first, last }]`, points of a side the measuring was not sure of,
  both ends included and counted from 0; `last` before `first` runs across the end of the loop. Absent
  when there are none.
- `adjustedByHand` says whether somebody has moved them since they were measured, `measured` when that was.

Edges that cannot be a circuit's are read as none, and the rest of the file is still used: a side with
a single point or more than 50,000, both sides empty, or a coordinate that is not a place on Earth.

**Each side must be in driving order and on its own side of the road.** One listed the other way round, or
given as `left` when it is the right edge, is kept in the file and not used: Replay estimates that side,
and still uses the other if that one is right.

## Logbook entry (`.onboardsession`)

One JSON file per session in `~/Library/Application Support/OnboardStudio/Logbook` (#345), written
by `Logbook.write` with ISO 8601 dates and sorted keys: `id`, `file` (`path`, `bookmark` as
base64, `contentHash` SHA-256 hex, `byteCount`, `importerID`), `circuitID`, `trackName`,
`configuration` (the layout driven, #549; absent = the circuit's usual layout), `date`,
`car`, `driver`, `laps` (`[{ number, seconds, isComplete, cones, offCourse, notCounted }]`, `notCounted`
being why the driver left the lap out — `traffic|flag|offTrack|other`, #554 — absent when it counts),
`lapMarks` (the laps left out, `[{ id, time, reason }]` with `time` a moment inside the lap in the
file's seconds, #554; absent = none), `bestLap`, `bestLapNumber`, `optimalLap`, `optimalSources`
(the lap numbers the optimal lap is spliced from, #554; absent until the laps are read again),
`fastestRollingLap`, `topSpeed` (m/s), `distanceMeters` (#355), `notes`, `tags`, `conditions`
(`{ weather: sunny|cloudy|overcast|rain|mixed, track: dry|damp|wet|drying|greasy, ambientCelsius, tyres, setup }`,
every key optional, #348; `lookedUp`, a list of `weather`, `track` and `air`, names the ones filled
in from the weather record, #560, absent when none were), `weatherLookedUp` (when the weather was
looked up, #560; absent = not yet), `projects` and `exports` (`[{ path, name }]`, #349), `corners`
(`[{ index, label, brakePointMeters, minimumSpeed, exitSpeed, timeInCorner }]`, the best lap's, #353),
`cornerMeasurement` (which corner measurement read them, #438; absent = 1), `lapMeasurement`
(which reading the laps are from, #498; absent = 1), `attributeMappings` (what this session's
attributes are read from, #931, the table a video keeps in [project-format.md](project-format.md);
absent = nothing of its own), `figuresMappingKey` (the mapping the figures were read with, a short
hash; absent = none), `lapFiguresBehind` (the figures of the laps are still from another mapping, as the line
that timed them has moved: its `mappingKey`, and the `line` they were last looked for with; absent = they
are not), `unreadMappingKey` (the mapping its file could not be read for; absent = it
could), `added`, `modified`.
An exported logbook (#350) is a folder of these files plus `garage.json` and, when asked, `Files/`
with each session's data file as `<hash prefix>-<original name>`; the written entries' `file.path`
is then relative to the folder. Only `file` is required to read one. `garage.json` in the
same folder is `[{ id, name, notes, attributeMappings }]`, the last absent when the car has none (#931), and `goals.json` (#461) is `[{ id, circuitKey (`Q…|Club Course` for a configuration, #549), target, car,
by, set }]`, `target` being one of `lapTime { seconds }`, `consistency { seconds }`,
`cornerTime { label, seconds }` or `cornerSpeed { label, metersPerSecond }`; an import adds the
goals the logbook does not have, by id. Design in [logbook.md](logbook.md).

An entry written since v0.34.0 also carries `trackDayID` (the day it belongs to, below) and
`durationSeconds` (first sample to last), both optional on the way in.

## Track day (`.onboardday`)

One JSON file per track day in the same folder (#392), the same encoder: `id`, `date` (the day,
as midnight local time in ISO 8601), `circuitID` (Wikidata id, when the circuit is in the
catalogue or was chosen from it), `trackName` (typed when it is not), `car`, `driver`, `notes`,
`tags`, `conditions` (as an entry's), `clips` and `added`, `modified`. Only `date` is required.
Each clip is `{ id, path, bookmark, byteCount, fingerprint, chapterPaths, durationSeconds,
recordedAt, recordedAtSeconds, clock, hasGPS, sessionID, matchedBy, lineUp }`: `fingerprint` is the
SHA-256 of the file's first mebibyte and its length (a 20 GB clip is not read through), `chapterPaths`
the GoPro chapters that follow the first, `recordedAt` when the camera's clock says it started, to the
whole second like every date here, `recordedAtSeconds` (optional, #971) the same moment as seconds
since 1970 with its fraction, which counts only when it is in the second `recordedAt` names, and `clock`
where that came from, `sessionID` the entry it belongs to and `matchedBy` one of `clock`,
`onlySessionThatDay`, `byHand`, `onlySessionWithoutClip` (#757: added to a day its clock did not
say, and overlapping none of its sessions, it went with that day's one session that had no clip; a word a later build adds reads as not
matched). `lineUp` (optional, #751) is `{ sessionID, sessionTime }` for a clip matched other than by
the clocks — given by hand, or by either of the two `only…` rules — whose camera clock does not put
it in its session: the session's own seconds at the recording's first frame, found from the
clip's sound or picture motion against the log's speed; `recordedAt` stays as the camera said. A
file without it reads as before, and it means nothing once `sessionID` names another session. An exported
logbook includes the days its sessions belong to; clips are written by path alone, never copied.
