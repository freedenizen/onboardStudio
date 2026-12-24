# Test fixtures

All fixtures are small and synthetic; none are copied from third-party files.

| File | Format | Notes |
|---|---|---|
| `test-3s.mp4` | H.264/AAC video | 3 s, 640×360, 30 fps `testsrc2` + 440 Hz sine. Regenerate with `Scripts/make-fixture-video.sh`. |
| `racerender-basic.csv` | RaceRender CSV | `# RaceRender Data` header, two `# Lap N:` tags, `hh:mm:ss.nn` times, MPH speed, `*OBD` column with `OBD_Update`, one row with a missing field. |
| `coaching-laps.csv` | RaceRender CSV | Four laps of a synthetic stadium circuit at 5 Hz, driven fast, slow, fast, fast, with brake and throttle columns: corners, a best lap and something for the Coaching window to say. Regenerate with `Scripts/make-coaching-fixture.py`. |
| `.circuit/coaching-laps-at-circuit.csv` | RaceRender CSV | The same circuit driven fast, fast, slow, fast and placed at the catalogue's coordinate for Thunderhill Raceway Park, so the circuit is recognised: filing a session under a configuration of a known circuit (#549). In a hidden folder, as `.runs` is, so tests that add every fixture as a track day are unchanged. Regenerate with `Scripts/make-coaching-fixture.py`. |
| `racechrono-v3.csv` | RaceChrono Pro CSV v3 | Metadata preamble, units + source rows, duplicate `speed` columns from gps/calc/obd, one duplicated timestamp row, blank OBD cells, lap_number 8→9→10. |
| `session.rcz` | RaceChrono archive | GPS, IMU and two vehicle channels of a type RaceChrono's table does not have (29001, and 29033 at the front), so it is an archive of *unnamed* channels. Regenerate with `Scripts/make-rcz-fixtures.py`. |
| `.archives/named-channels.rcz` | RaceChrono archive | CAN, OBD-II, another vehicle device and a GPS, with known types (positions and numbers included) and unknown ones (#921). Synthetic, from the same script. In a hidden folder, which a whole-folder import passes over. |
| `racechrono-v2.csv` | RaceChrono Pro CSV v2 | Same preamble as v3 but a single header row of display names with units in parentheses and ` *calc`/`*canbus`/`*acc`/`*gyro` source suffixes; `Lap #` blank before lap 1, blank CAN cells. |
| `activity.tcx` | TCX | Two laps of two trackpoints with HR, cadence, speed and power extensions. |
| `track.nmea` | NMEA 0183 | GGA/RMC/GLL sentences incl. a void (`V`) RMC that must be skipped and a GLL-only fix. |
| `session.vbo` | Racelogic VBO | `[header]`, `[column names]`, `[data]`; lat/long in minutes (long west-positive), velocity km/h, lap number. |
| `.runs/autocross.vbo` | Racelogic VBO | Three runs of a synthetic autocross at 5 Hz with `Start` and `Finish` gates in `[laptiming]`: two finished (52 s and 65 s), one a DNF; the course passes the finish once mid-run. In a hidden folder, which a whole-folder import skips (#838), so tests that add every fixture as a track day are unchanged. Regenerate with `Scripts/make-runs-fixture.py`. |
| `.performance/drag.vbo` | Racelogic VBO | Two standing starts on a straight, level road at 10 Hz with a distance column and no laps: 4 m/s² for 14 s, then 5 m/s² for 13 s, each braked to standing still (8 and 10 m/s²), so 0–60 mph is 6.706 s and 5.364 s, the quarter mile with a 1-ft rollout 12.342 s, and the shorter 60–0 35.97 m. In a hidden folder, which a whole-folder import skips. Regenerate with `Scripts/make-performance-fixture.py`. |
| `.line-up/line-up-logger.csv`, `.line-up/line-up-ecu.csv` | RaceRender CSV | A GPS logger's 90 s at 10 Hz (position, MPH, RPM, throttle) and an ECU's 60 s at 20 Hz (RPM and throttle, no GPS) on its own clock, whose second 0 is the logger's 17.5: revs that rise and fall without repeating, for **Line Up with…** (#562, #842). In a hidden folder, which a whole-folder import skips. Regenerate with `Scripts/make-line-up-fixtures.py`. |
| `.runs/autocross-no-gates.vbo` | Racelogic VBO | The same three runs with no `[laptiming]`: a start and finish to be suggested from the driving. |
| `.weather/open-meteo-hourly.json` | Open-Meteo hourly JSON | A synthetic answer for 14 June 2026, 00:00–17:00 GMT, in `timeformat=unixtime` (#560): rain at 01:00–02:00 (0.7 mm), dry and clearing to 25 % cloud by 13:00, then rain every hour from 15:00 (1.2, 0.8, 0.2 mm). Read for the air, the sky and the surface of sessions at 05:00, 12:00, 13:30 and 14:30. In a hidden folder, which a whole-folder import skips. |
| `.aerial/export-image.json`, `.aerial/query-year.json` | ArcGIS image service JSON | Hand-written answers in the shapes the USGS's NAIP service gives (#918): where a 400 × 333 picture is and the slightly wider extent it has; items of three years, of which the newest picture (category 1) is 2022 and an overview is newer. |
| `.aerial/aerial.png`, `.aerial/blank.png` | PNG | An invented place from above, a colour of its own in each corner (red north-east, blue north-west, yellow south-east, white south-west); and what the service answers outside its coverage, transparent all over. Regenerate with `Scripts/make-aerial-fixture.py`. |
| `harrys.csv` | Generic CSV (Harry's LapTimer profile) | Signature line + named columns with units in parentheses. |
| `generic.csv` | Generic CSV | Unknown app: `hh:mm:ss.nn` time and fuzzy column names (`mph`, `course`, `lateral g`). |
| `track.gpx` | GPX 1.1 | Six timed track points with elevation and Garmin `hr` extension, one untimed point, fractional-second timestamps. |
| `slice.onboardproj/` | Onboard Studio project | Video on the left half, speedometer, track map, g-force, lap timer and RPM readout on the right, fed by `racerender-basic.csv` with a 1 s sync offset. |
| `map-picture.onboardproj/` | Onboard Studio project | A video and a track map saved with `"background" : "satellite"`, which the inspector no longer offers (#919). Open or render it with `ONBOARD_TEST_MAPS_DIR` naming a scratch folder, so that the picture is an invented one and nothing is asked of Apple Maps. |
| `track-road.onboardproj/` | Onboard Studio project | A Track Map that draws the road of `coaching-laps.csv`’s circuit (#918) from edges in the project itself, wider along one straight and with one side of a bend missing. Regenerate with `Scripts/make-track-road-fixture.py`. |
| `schema-18.onboardproj/` | Onboard Studio project | Written by the last build before #930 and not to be regenerated: two clips, one with a head trim, and `racechrono-v3.csv` lined up with them by the project's own syncs, with the Classic Dash. It opens and renders as it did. |
| `Goldens/*.png` | golden images | Reference renders for `RenderKitTests`; regenerate with `UPDATE_GOLDENS=1 swift test --filter Golden`. |
| `test-1s.mts` | MPEG transport stream | 1 s, 320×180, 25 fps, no audio. AVFoundation cannot open it; exercises the ffmpeg remux fallback. |
| `stereo-1s.mp4` | H.264/AAC | 1 s, 160×90; 440 Hz tone on the left channel only, 880 Hz on the right. Used to verify volume/balance/channel processing. |
| `arrow.png` | PNG | 32×32 red up-arrow on transparency for image-object tests. |
| `test-rot180.mp4` | H.264 | 1 s, 320×180 test pattern whose display matrix says rotate 180°, as an upside-down mounted camera records. Guards that the compositor honours the track's preferred transform. |
| `test-4x3-1s.mp4` | H.264 | 1 s, 320×240 test pattern, no audio: a camera whose shape is not the 16:9 frame's, which a new project crops to fill it (#705). |
