# RaceRender 3 parity audit

Status of every RaceRender 3 feature (from its documentation) in Onboard Studio 0.12, ticked after
the M14 audit. ✅ done, ◐ partial, ❌ not implemented.

## Inputs

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Video / audio / image / data files | ✅ | One input feeds many objects |
| Trim, rotation, mirror H/V, crop per edge | ✅ | Rotation is 0/90/180/270 in the UI; any angle in the file. Crop by dragging on the preview too (⇧C), held to a shape if wanted |
| Zoom and pan the picture | ✅ ahead | One Frame for every clip, set with fields or by dragging the frame over the whole shot on the preview (⇧T) |
| Brightness / contrast / saturation / hue / sharpness | ✅ | |
| Chroma key (colour + tolerance) | ✅ | Plus softness |
| Fisheye / 360 unwrap (FOV, pan) | ✅ | Fisheye and equirectangular, yaw/pitch/roll, runtime Metal kernel |
| Clip stabilisation | ✅ | Not in RaceRender. From the camera's motion data (GoPro HERO8+ CORI), from the picture's own movement (any camera), or with a user-installed Gyroflow, whose steadied picture replaces the recording's while telemetry and sync stay with the recording |
| Audio volume / balance / channel select | ✅ | |
| Play speed, start position, offset in video | ✅ | `SyncSettings` |
| Slow motion and freeze frame over part of the video | ✅ | Not in RaceRender, which has one play speed per input. A speed for In to Out and a hold at the playhead (#443), the overlays slowed and held with the picture; corner exports slow their braking zone and hold where the reference braked (#360) |
| Containers AVFoundation cannot open (MTS, AVI, MKV) | ✅ | Converted with ffmpeg when installed |

## Data input

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Column → channel mapping with fallbacks, unit factors | ✅ | Attribute-first mapping: one row per attribute, set per session / per car / for all sessions, which videos follow, and per video / per input for a file that is no session |
| Unit conversion for display | ✅ | Source unit and display unit per attribute, overridable per object; pressure, temperature, speed, length and angle families |
| Sample-rate boost with GPS-aware interpolation | ✅ | Resample + GPS-update-aware policy |
| Smoothing | ✅ | Set for a car or a session in the Logbook, which videos follow, or for a video by itself; the Logbook's lap times stay as recorded |
| Speed / heading from position, heading offset | ◐ | Derived speed/heading/distance; no heading offset field |
| Calculated fields | ✅ | Expression language, checked as it is typed; for all sessions, a car or a session in the Logbook, which videos follow, or for a video by itself |
| Lap detection (line by lat/lon or "position at this time", tolerances, ignore first N, sub-sample precision) | ✅ | Map pick, heading tolerance, half width, ignore-first-N, interpolated crossing |
| Point-to-point runs (autocross, hill climb, stage) | ➕ | Not in RaceRender (TrackAddict's *Segment* mode): **Timing ▸ Runs** times each run from a start line to a separate finish line, runs told apart by the car stopping; a VBO file's finish gate does it on its own (#552). In the Logbook too, with no video: the lines are suggested and moved on a map of the drive, which says how many runs they give and the best (#1021) |
| 0–60, quarter mile, 60–0 (performance runs) | ➕ | Not in RaceRender (TrackAddict's *Drag* mode, Dragy, a VBOX Performance Box): every standing start and stop, with a timeslip's 1-ft rollout and trap speeds, in the Logbook, in Trends with personal bests per car, and on a Stat Card; measured on its own for a log with no laps (#553). No live drag tree yet |
| Sector splits for every lap of a session | ➕ | Not in RaceRender, whose sector times are an overlay (TrackAddict's lap list, AiM's Split Times Report): the Logbook lists each lap's sectors, gap to the best and top and lowest speed, with the best of each column picked out (#557) |
| Data Sync Wizard | ✅ | Plus timestamp auto-sync and motion (audio) auto-sync, which RaceRender lacks |

## Display objects

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Common: label, input, X/Y/W/H %, aspect lock, transparency, mirror, RGB mask, volume/pan | ✅ | |
| Lock an object; group objects | ✅ | ⌘L lock (skipped by clicks, arrows and delete); ⌥⌘G groups that move, resize and nudge as one |
| Cut, copy, paste and duplicate objects | ✅ | **Edit ▸ Cut / Copy / Paste** and **Duplicate** (⌘D), within a video or into another, where a copy binds to that video's data as a template's objects do |
| Layer order | ✅ | Arrange ▸ Bring Forward / to Front / Send Backward / to Back (Keynote's keys), or drag rows in the front-first sidebar |
| Video details (track, car, driver, date) in text | ✅ | Beyond RaceRender: `{track}`-style keys in any Text object, filled in from the data file, plus the owner's own details; **Title Card** object |
| Font per object | ✅ | Font, typeface and text size on every object that draws text, plus a video-wide font objects follow until they choose their own |
| Video, Audio Only | ◐ | Video ✅; audio-only inputs mix without an object (an `.audio` input) |
| Shape, Text, Embedded Image (data-driven rotation/opacity/flash) | ✅ | |
| Track Map (two-vehicle) | ✅ | Second vehicle; the lap being driven coloured by any channel with a legend, which RaceRender cannot do (#561). Ahead too: the track can be drawn as a road at its real width, between the circuit's measured edges, where RaceRender has a line of one width (#918) |
| Map background behind the Track Map | ❌ | No longer offered: ours came from Apple Maps, whose terms do not expressly allow its pictures in a published video. A video saved with one keeps it (#919) |
| Speedometer, Tachometer, Gauge (Gauge Designer) | ✅ | |
| Bar / Level, 2D Graph (vs time/distance/channel), G-Force Plot | ✅ | Graph vs time, distance, lap (with a best-lap ghost) or any channel (X-Y, with a fading trail); time and distance graphs can show what is coming as well as what has been |
| Gear, Lap Counter, Timer (all modes), Text Data (formatting) | ✅ | Timer: current/last/best/session/video/time-of-day/delta-to-best, plus *Projected lap* (not in RaceRender); a delta or projection can compare with the compared lap of a lap comparison; *Best lap* shows the session's best from the first frame or the best so far (#792) |
| Enhanced (scripted) object | ✅ | JavaScript instead of RaceRender's C-like language; RaceRender-style names shimmed |
| Warning lights (brake / ABS / DSC "Enhanced Display" styles) | ✅ | Native **Indicator** object: ISO ABS and traction glyphs, warning triangle, round light or text; any channel + condition + threshold (templates bind to the logger's channel by name, with a suggested threshold from its range), hold time, flash, glow |
| Translucent steering wheel and glass instruments (manufacturer track-app look) | ✅ | Native **Steering Wheel** object, gradient-filled shapes, video-wide overlay opacity, **Glass Cockpit** and **Cockpit with Graph** templates |
| Delta columns added by an external script (`speed_delta_vs_best`, `time_delta_vs_best`) | ✅ | Derived natively as `lapDelta` / `speedDelta` channels for every object, against the session's best full lap; ± **Delta Bar** templates; verified sample by sample against the user's Python script |
| "Timing and deltas" strip (script in the user's project) | ✅ | Native **Timing Panel**: best/previous/current with editable headings and optional lap numbers, speed and time lanes against the best or the previous lap |
| Threshold colours on readouts (water/oil script) | ✅ | Text Data warning zones |

## Gauge Designer

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Needle / dual-needle / graph styles | ✅ | needle, dualNeedle, arc |
| Sweep ≤ 360°, rotation, CCW | ✅ | |
| Needle length / tail / width / hub / taper / colours | ✅ | |
| Large/small ticks + labels, declutter | ✅ | |
| Threshold colours with gradients on needle/marks/face | ✅ | Zones with targets |
| Custom face image, needle smoothing | ✅ | |

## Scripting (Enhanced objects)

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Background (once) + foreground (per frame) scripts | ✅ | `background(canvas)` / `frame(canvas, data)` |
| Text / number / time, dot, line, rect, rrect, circle, poly, gradients | ✅ | |
| Bezier curves | ❌ | Not in the canvas API yet |
| Data accessors, lap timing functions, math/string utilities | ✅ | JavaScript's own Math/String plus helpers |

## Timeline and multi-camera

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| Segments at video times, inherit/override per property | ✅ | Visibility, frame, opacity per object |
| Shifting a segment moves later ones | ✅ | |
| Camera switching, PIP, split, quad | ✅ | Layout presets |
| Two laps side by side | ✅ | Not in RaceRender: **Compare Laps** retimes the second lap's clip to stay level by distance, from one session or two, with the delta between them |
| Coaching | ✅ | Not in RaceRender: **Session ▸ Coach…** reads a lap against the best lap, the fastest rolling lap, the spliced optimal lap, another lap or another file's lap — corners ranked by time lost, the phase, what happened and what to try; `onboard coach` on the command line; **Export Coaching Debrief…** writes the session as one video of cards and corners; **Export Coaching Sheet** writes the debrief as a one-page PDF or Markdown |
| Laps that don't count | ➕ | Not in RaceRender: a lap left out in the Logbook or the Coaching window for traffic, a flag or an off is never the best, optimal or rolling lap, nor in the consistency, personal bests or Trends; the Logbook names the laps the optimal lap is spliced from. The video still counts every lap |

## Output

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| H.264 / HEVC MP4 up to 4K, size presets, fps, bitrates, audio settings | ✅ | Plus ProRes 4444 and HEVC-with-alpha overlay-only exports |
| Range: whole / time span / laps | ✅ | Plus *Every lap, one file each* (not in RaceRender): a folder of one video per lap, out/in and slow laps optional |
| 360° spherical metadata | ✅ | |
| YouTube upload | ✅ | Device-code sign-in, resumable upload (needs the user's own OAuth client) |
| Templates, object style import/export | ✅ | `.onboardtemplate`, `.onboardstyle`; your own templates in the Templates window with pictures, renamed, duplicated, shared and deleted from a right-click |
| 3D lap replay with several laps as cars | ➕ | The Replay window (v0.35.0): a road from the session's GPS and altitude, laps from any logbook session, five cameras; RaceRender has no 3D view |
| RaceRender `.rrt` / `.rrp` files | ❌ | Undocumented binary format; not reverse-engineered |

## Data formats

| RaceRender | Onboard Studio | Notes |
|---|---|---|
| RaceRender CSV, GPX, TCX, FIT, NMEA, VBO, generic CSV/TSV (TrackAddict, Harry's, RaceChrono, AIM, MoTeC…) | ✅ | Own FIT decoder; header profiles for common apps |
| RaceChrono `.rcz` archives | ✅ | Imports on its own, with the logger's own lap list and the usual channels named as in its CSV |
| GoPro GPMF embedded GPS | ✅ | Own MP4/GPMF reader (AVFoundation hides the track) |
| Sony / DJI / Garmin camera metadata | ◐ | DJI SRT and Garmin FIT sidecars, Sony XML clock; Sony `rtmd` embedded GPS not read |
| How good the GPS data is | ➕ | The import report rates a file's positions Good, Fair or Poor — rate, dropouts, jumps, the logger's accuracy, HDOP and satellites, a missed start/finish line — and says how close its distances are; the Logbook rates every session in a GPS column; Coaching rounds its distances to what the GPS supports; thresholds in Settings; a **GPS rate** channel (#555). RaceRender shows none of it |
| Start/finish line per session | ➕ | Set in the Logbook for one session, on a map of the drive, with the laps it would give said before it is kept: its file's laps, its circuit's line or one of its own (#934). Moving the circuit's line times its other sessions again, with one Undo. A video follows its session, and one from an earlier version, which has its own, can be told to, or can save its own for the circuit: that times the sessions there again too, after saying how many |
| Two loggers read as one session | ➕ | An ECU's or CAN logger's file is given to a session in the Logbook and lined up with it by a channel both recorded, by itself when the match leaves no doubt, else by an offset set with the two drawn over each other; Coaching, Lap Analysis, Replay and the telemetry export then have the channels only it has, and every video of the session has the file in its place; one saved before is asked once which line-up to keep (#936). RaceRender takes several data files in a project and lines them up there |

## Performance (M14 measurements, M2 MacBook-class Apple silicon, HERO13 4K source)

| Case | Result |
|---|---|
| Overlay drawing, 11 objects, 1080p | 4–6 ms/frame (≈ 180 fps) |
| Overlay drawing, 11 objects, 4K | 18 ms/frame (≈ 55 fps) |
| Full export, 1080p HEVC | 3.7× real time (111 fps) |
| Full export, 4K HEVC | 1.9× real time (58 fps) |
| Memory | Flat: +13 MB over 300 frames; the two-hour synthetic session test allows +200 MB |

`onboard bench [--project X] [--size WxH] [--export --codec hevc --seconds 60]` reproduces these.
