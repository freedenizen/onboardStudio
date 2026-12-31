# Coaching

Design for the coaching features: what the app says about a lap beyond showing its numbers, and
what it says to try next time. Written from a survey of the coaching tools drivers actually use,
from the data-analysis literature, and from how HPDE instructors debrief, all recorded below so the
reasoning can be re-checked rather than taken on trust.

Milestones: **v0.29.0 — Coaching: where the time went** (#315–#322), **v0.30.0 — Coaching in the
video** (#323–#329), **v0.31.0 — Coaching between sessions** (#330–#335).

## The gap

Onboard Studio measures a lot — laps, sectors, the optimal lap time, deltas to the best lap,
Compare Laps side by side, the corners of the circuit — and interprets none of it. A driver still
reads a delta graph and works out for themselves that the time went in Turn 4 because they braked
early. Every coaching product surveyed does that step for the driver, and an instructor does it in
person after each session, with a track map and three things to try in the next one.

Two forms were asked for: **in the app**, after the session, interactively; and **in the video**,
so a rendered lap can carry its own debrief. Real-time in-car coaching is not one of them (see
*Deliberately not doing*).

## What the field does

Surveyed 2026-11-01. The products converge on one shape, and the shape is what is built here.

| Product | What it does with a lap | Source |
| --- | --- | --- |
| **Coach Dave Delta — Auto Insights** (sim) | Splits every corner into **braking, entry, apex, exit**, says which phase cost time against a reference lap, ranks the corners, and in 2.0 recognises **linked corners** ("compromising T3 for T4") | [docs](https://coachdaveacademy.com/documentation/how-to-use-auto-insights-ai-coaching-in-delta/), [2.0 announcement](https://coachdaveacademy.com/announcements/auto-insights-2-ai-driving-coach-delta/) |
| **Garmin Catalyst** (real cars) | After the session, the **top three opportunities** ranked by time available; for braking, a **video frame at the better lap's brake point** as a sight picture; a **True Optimal Lap** spliced from the best segments; audio cues in the car | [Grassroots Motorsports, a year on](https://grassrootsmotorsports.com/articles/year-later-garmin-catalyst-still-revolution/), [Speed Secrets](https://speedsecrets.com/q-can-you-tell-me-about-the-garmin-catalyst/) |
| **Trophi.ai** (sim) | Corner-by-corner time-loss ranking, technique grading per phase, reference laps from experts and the community | [features](https://www.trophi.ai/sim-racing-coaching) |
| **Track Titan** (sim) | "Coaching Flows": the single biggest mistake across the lap and how to fix it; braking-zone by braking-zone analysis | [tracktitan.io](https://www.tracktitan.io/), [review](https://moorepodiums.com/track-titan-review-iracing-ai-coaching/) |
| **Garage 61** (sim) | The delta graph first ("look for where the line is steepest"), a **driving-line offset graph** (left/right of the reference), brake and throttle overlays against thousands of laps | [changelog](https://garage61.net/whatsnew) |
| **Racelogic Circuit Tools** (real cars) | **Delta-T** aligned by **GPS position** rather than distance, because two drivers' lines differ by more than 10 m over a lap; side-by-side video stepped a sample at a time; "are you braking where the faster driver brakes?" as the method | [How to use Circuit Tools to become faster](https://en.racelogic.support/VBOX_Motorsport/Software_Info/Circuit_Tools/Knowledge_Base/How_to_Use_Circuit_Tools_to_Become_Faster), [Delta-T](https://www.racedatasystems.com/pages/analysis-software-racelogic-circuit-tools-html) |
| **AiM Race Studio 3** | Time Compare; the map coloured by it; per-corner and per-straight **reports** with braking and acceleration items; math channels for time spent braking, cornering and **coasting** | [analysis manual](https://www.aim-sportline.com/docs/racestudio3/manual/html/analysis.html) |
| **MoTeC i2** | Time Variance; section **channel reports** (min, average per section); the **fastest rolling lap** — a real contiguous lap-length stretch timed from anywhere — beside the theoretical ("eclectic") lap; consistency highlighting | [forum](https://www.motec.com.au/forum/viewtopic.php?f=26&t=3664), [product page](https://www.motec.com.au/products/I2) |
| **Apex Pro** | A grip-utilisation score from an IMU model, shown as lights | [apextrackcoach.com](https://apextrackcoach.com/) — a different idea, not pursued here |
| **Blayze** (human coaches) | A 10–12 minute video debrief, corner by corner, to re-watch between sessions; the car's view out of the windscreen is what matters, overlays are not needed | [methodology](https://blayze.io/blog/car-racing/blayze-motorsports-coaching-methodology) |

What an engineer or coach reads off a corner, from Segers' *Analysis Techniques for Racecar Data
Acquisition* (SAE, 2nd ed., chapter 14 "Analyzing the Driver"), AiM's sample math channels and
OptimumG's columns in *Racecar Engineering*: the brake point and how hard; where the brakes came
off and how much of that overlapped with cornering (trail braking); the turn-in point; the
**minimum speed and where it fell relative to the apex**; entry and exit speed; where the throttle
came back and where it reached full; **coasting** (neither pedal); time in the corner; peak lateral
G; steering smoothness. And across laps, **consistency**: the spread of brake point and minimum
speed in each corner. A recurring warning in all three: brake-point comparison is meaningless once
the two laps' distances have drifted apart by more than about 5 m.

How instructors debrief, from the Metro NY Region PCA instructor training manual and Ross Bentley's
*Speed Secrets* column: with a track map; three goals for the next session; goals phrased as
**experiments** ("brake at the 2 board instead of the 3 and see whether exit speed improves"), not
targets ("two seconds faster"); from the second session on, one or two corners at a time.

## The shape

Everything below is one pipeline. Each stage is a plain value in `TelemetryKit`, so the window,
the CLI, the video objects and the next-session plan read the same result.

```
LapProfile(lap)  ──┐
                   ├─ LapDeltaTrace ─┐
LapProfile(ref)  ──┘                 ├─ CornerComparison per corner ─ Opportunity, ranked ─ CoachingNote
CornerDetector(ref) ─────────────────┘
```

### Profiles: a lap as functions of distance

`Sources/TelemetryKit/LapProfile.swift` (#315). A `LapProfile` is a stretch of session time — a
lap, or any window — resampled onto a grid every 2 m of distance travelled. It carries elapsed
time, position and heading, and the recorded channels that matter to driving (speed, throttle,
brake, brake pressures, longitudinal and lateral G, steering, RPM, gear), each in its canonical
unit.

**The grid is in metres, not seconds**, for the same reason `CornerDetector` resamples: a brake
point found on a 10 Hz GoPro log and one found on a 100 Hz RaceChrono log must be the same kind of
number. Two metres is finer than any GPS fix and coarser than nothing a driver can act on.

**What the logger did not record is derived where the physics allows**, and the profile says so:

| Channel | When derived | How | `source(of:)` |
| --- | --- | --- | --- |
| Speed | no speed channel | distance per time across the step either side of each grid point | `.speedTrace` |
| Longitudinal G | no `longitudinalG` channel | `v · dv/ds`, smoothed over 25 m | `.speedTrace` |
| Lateral G | no `lateralG` channel | `v² · κ`, κ the heading change per metre of the path, smoothed over 25 m; positive turning right, the sign the recorded channel uses | `.position` |
| Heading | always, when there is position | bearing from the grid point before to the one after | `.position` |

A GoPro, a phone, a RaceBox record none of throttle, brake or steering; these derivations are
what let the rest of the pipeline say anything about a braking zone for them. The derived values
exist only in the profile. They are never added to the session, so no saved project renders
differently because they exist.

### Alignment: lining two laps up

`Sources/TelemetryKit/LapDelta.swift` (#315). A `LapDeltaTrace` is the lap's elapsed time minus
the reference's at each grid point of the reference, positive behind; the change in it across a
stretch is the time lost there, which is what "0.3 s lost in Turn 4" means. Three alignments:

- **By distance**, metre for metre. Right when both laps follow the same line, which two laps of
  one session do to about a metre: lap-to-lap spread on the reference Sonoma session is 0.9 m
  median (`docs/tracks-and-sectors.md`). It is what sectors, the delta channels and the Sector
  Times panel already use, so the coaching numbers agree with the overlays.
- **By fraction of lap**, for two laps of different length without positions: what `LapTimeWarp`
  does to keep two pictures level. A fallback, and the trace's `confidence` says so.

- **By position** (`Sources/TelemetryKit/PositionMatcher.swift`, #316), for a lap from another
  session or another driver. A different line, a different logger or a start/finish line placed
  a few metres differently changes a lap's length by around 1 %, and by fraction that is 30 m by
  the end of a 3 km lap — the drift MoTeC warns makes brake-point comparison meaningless. Each
  point of the reference's grid is matched to the nearest point of the other lap's line, looking
  only ±60 m along that line from the previous match so the match never jumps to the far side of
  a tight circuit and never runs the lap backwards. That gives the other lap's distance at the
  same place and, for free, the **lateral offset** between the two lines, positive to the right
  of the reference's direction of travel. Racelogic's Delta-T is built the same way for the same
  reason.

  Three details worth keeping: the first point is looked for in the first quarter of the other
  lap and, failing that, the last quarter, because two lines overlap at the start/finish and the
  nearest point to the reference's start is as likely to be just before the other lap's end as
  just after its start — a closed lap is searched round its ends for the same reason; the match
  falls back to fraction of lap with `confidence = 0` when more than a twentieth of the points
  are further from the line than the tolerance (30 m by default), or when the other lap does not
  begin near the reference's start, so a lap timed from elsewhere on the circuit is refused
  rather than mis-aligned; and `lapDistances` is kept on the trace, which is how a corner found
  on the reference is read at the right place on the other lap.

`confidence` is a guide, not a measurement: by distance, 1 when the two laps are the same length
to within 2 %, falling to 0 at a 10 % difference; by fraction, 0 at 20 %; by position, one minus
the median separation of the two lines over the tolerance, and 0 after a fallback. Measured on the
synthetic circuit moved 3 m sideways: matched within 3 m everywhere (an east–west straight is 3 m
further along one line than the other), the offset reads −3 m through the right-hander that heads
south and +3 m through the one that heads north, and nothing on the straights that run east and
west. On a circuit with 1 % longer straights, each apex meets its own apex within 1.5 m where
alignment by distance is 6 m out.

### References: what a lap is compared with

Four, all producing a `LapProfile` (#317 for the last two):

| Reference | What it is | Why |
| --- | --- | --- |
| **Best lap** | the session's quickest complete lap (`LapDeltas.sessionBest`) | the default; zero setup |
| **A lap from another input** | another session's or another driver's lap, as Compare Laps already takes | the coaching case with the most to teach; aligned by position |
| **Optimal lap (spliced)** | the best sector of each lap, joined by distance; MoTeC's eclectic lap, Garmin's True Optimal Lap | the lap the driver has already shown they can do, 1:54.54 against 1:56.88 at Sonoma; speed is discontinuous at the seams and the UI says which laps it was spliced from |
| **Fastest rolling lap** | the quickest lap-length stretch starting anywhere, found by sliding a window of the median lap length over the distance channel within the complete laps so the pit lane cannot win | the timing line cuts a driver's best sequence of corners in two more often than not; MoTeC's term |

Both of the last two are **spliced profiles** (`Sources/TelemetryKit/LapProfile+Splicing.swift`,
`CoachingReference.swift`, #317): stretches of several laps joined end to end on one grid, the
clock running on across the joins. A rolling lap that straddles the line is re-based to it — the
piece after the line first, then the piece before it — so its distances are distances into a lap
and its corners line up with every other lap's; one that happens to lie within a lap is that lap.
The optimal lap is one cut per sector, from the lap that set that sector's best, over the
layout's distances, so its duration is the Sector Times panel's theoretical time to the
microsecond. Every profile lists its `pieces`; `seams` is where they join, for a tick on the map
and for a warning when a corner straddles one, since speed and the pedals can step there.

The rolling window is found by sliding one lap length along the distance channel within the
complete laps — so the pit lane and an out lap can never be part of it — and interpolating the
moment the length is reached; a later window must be quicker by more than a millisecond to take
over, so steady laps give the first lap rather than wherever floating point dipped. The optimal
lap uses the session's own sectors when it has them, and corner-aware sectors otherwise.

Measured on the synthetic fixtures: a fast stretch the timing line splits in two is found as the
rolling lap within 0.5 s of its true start and is quicker than any whole lap; the spliced optimal
lap's duration equals `theoreticalLapTime` to 1 µs and its position is continuous at the seams.

### Corners: phases, metrics, time lost

Corners come from `CornerDetector` run on the **reference** lap and are applied to the compared lap
by distance, exactly as sectors are (`docs/tracks-and-sectors.md`). Each corner is split into four
phases that tile a window around it, so the time lost in the phases adds up to the time lost in the
corner:

| Phase | From | To |
| --- | --- | --- |
| Braking | the brake point | turn-in (the corner's start) |
| Entry | turn-in | the minimum-speed point |
| Apex | the minimum-speed point | throttle pick-up |
| Exit | throttle pick-up | the corner's end, extended to full throttle, capped at the next corner's brake point |

A corner never braked for has an empty braking phase. Without a throttle channel the apex phase
ends where longitudinal acceleration turns positive.

Per corner, per lap (`Sources/TelemetryKit/CornerMetrics.swift`, `CornerMeasurement.swift`,
#318): brake point (metres before the apex), peak braking G, brake release, trail-braking overlap,
entry speed, minimum speed and where it fell relative to the apex, exit speed, throttle pick-up,
full throttle, coasting time, peak lateral G, time in corner and steering smoothness. Every
threshold is a fraction of the channel's own range or a value in g, in `CornerMetrics.Options`
with defaults; none is tied to a logger. Every pedal reading records which channel it came from
(`CornerMetrics.Source`), so the window can say "from the speed trace".

Three decisions in the reading are worth not re-deriving:

- **Pedals by priority, then physics.** Brake point from the brake channel, else a brake
  pressure, else deceleration (a recorded accelerometer, else the speed trace) at or beyond 0.25 g.
  Throttle from the throttle channel, else acceleration beyond 0.05 g. Coasting and full throttle
  are reported only from recorded pedals: the physics cannot tell a lifted throttle from a light
  brake.
- **A deceleration threshold reads late.** On a smoothed trace the crossing comes some metres
  after the pedal went down — about `(threshold / effort − ½) × smoothing`, 8 m for a gentle
  0.3 g stop. The reading walks back to where the trace crosses half the threshold, which lands
  within two or three metres of the onset whatever the effort. On the synthetic fixture the
  speed-trace brake point is within 3 m of the recorded pedal's.
- **The straight after a corner is its exit.** A slow exit costs time all the way to the next
  brake point, so the exit phase runs there (the last corner's to the end of the lap), and the
  comparison hands over from one corner to the next at the earlier of the two laps' brake points.
  Nothing between the first brake point and the line is counted twice or left out; what is lost
  before the first brake point belongs to the previous lap's last corner.
- **Braking that begins after a corner has ended is the next corner's.** The slowest point is
  looked for up to 25 m past a corner's end, for a late apex; that window stops short of a brake
  application that begins after the end (#438). Without the cut, Sonoma's flat-out turn 1 took the
  braking for turn 2 as its own: a brake point 60 m *after* its apex and turn 2's braking speed as
  its minimum. Braking that begins inside a corner — a tightening one, braked past the apex — is
  still that corner's.

The apex a corner's metrics are relative to is `Corner.apexDistance`, and #318 changed how the
detector finds it: the middle of the stretch where curvature is within 2 % of its peak, rather than
the single highest sample. A constant-radius bend has no single tightest point and the old rule
put its apex at one end; the track map's corner numbers moved to the middle of such bends with it.

`CornerComparison` (`CornerComparison.swift`) pairs the two laps' readings for each corner and
reads the time lost in each phase off the delta trace, with the circuit's own turn names when
the session has them (`TelemetrySession.cornerNames(for:)`, pinned to the reference lap's apexes,
#548). The line offset at the apex comes with position
alignment (#316).

### Opportunities and notes

`Sources/TelemetryKit/Coaching.swift`, `CoachingNotes.swift`, `ConsistencyStats.swift` (#319).
`CoachingAnalysis.analyse` runs the whole pipeline for one lap against a reference: profiles,
alignment (by distance within a session, by position across two, unless the options say
otherwise), corners found on the **reference** and read on the lap at the aligned place, the
comparison per corner, the opportunities, consistency and a list of warnings for the window to
say out loud (alignment fell back; pedals read from the speed trace; a spliced reference changes
lap inside these corners; too few laps to judge consistency; recorded G that does not follow the
car).

**The gap.** `CoachingAnalysis.totalLoss` is the difference of the two lap times as the headline
prints them, each to hundredths (#818), so *Lap 2 (1:56.90) against … (1:56.88): 0.02 s behind*
adds up. `LapDeltaTrace.total` is something else: the delta where the reference lap ends, read
wherever the alignment matched that place on the lap, which leaves a lap that ran a few metres
further with those metres still to go, a few hundredths short. The corner
losses stay on the trace. A session from a project saved at schema 11 or earlier has
`legacyGapAtReferenceEnd` and keeps the trace's end, which its debrief's title card drew.

**Ranking.** Corners that lost at least 0.03 s, biggest loss first; the phase with the largest
loss is the opportunity's phase. A corner whose loss the next corner wins back entirely is a
compromise that paid — Coach Dave Delta's linked-corner case — and is not an opportunity. The top
three are the headline; every corner that lost time is in the list.

**Kind.** One of nine, by the first rule that fits the worst phase: braked early or late (brake
point more than 5 m from the reference's), braked softer (peak braking 15 % weaker), over-slowed
(minimum speed more than 2 % lower), minimum too late (slowest point more than 10 m after the
reference's), throttle late (pick-up more than 5 m later), coasting (0.3 s more off both pedals),
slow exit, and *line* when none of the pedals explains it, which sends the driver to the video.
Every threshold is in `CoachingOptions`.

**Consistency first.** `ConsistencyStats` reads every complete lap's corners and keeps the
spread (sample standard deviation) of brake point, minimum speed and time in corner, plus the
lap-time spread, over the **flying laps** — complete laps within 10 % of the best, so an out lap,
an in lap or a lap behind traffic says nothing about repeatability. A corner is consistent when
the brake points lie within 10 m and the minima within 5 %: on five flying laps at Sonoma the
minimum speeds spread 3–10 % by corner, and the corners a coach would call repeatable sit under
5 %. Three flying laps is the minimum. An inconsistent corner's suggestion begins "This corner
varies lap to lap (brake point spread 23 m): repeat your best lap's brake point first, then …",
because every coach says consistency before speed.

**Traffic and flags** (#571, `Sources/TelemetryKit/Traffic.swift`). The driver marks stretches of
the session as held up by traffic or under a flag (`TrafficSpan`, in session time, kept in
`CoachingSettings.traffic` and put on `TelemetrySession.traffic` by whoever reads the session —
the compile, the Logbook's source, `onboard coach --traffic`). A corner is covered when a mark
spans at least a quarter of the stretch it is read over (`CornerComparison.range`, read at each
grid point's session time through `LapProfile.times`, so a spliced reference is read in the laps
it came from); the quarter keeps a mark on one corner off the next, whose stretch begins where the
first one's ends. The reference is read against the marks only when it is a lap of the same
session. A covered corner is no opportunity and gets no note (`CornerComparison.traffic`); the
headline names the loss in corners covered on the lap (`trafficLoss`); consistency drops that
corner's reading on that lap and keeps the rest, judges a marked lap flying by its time with the
marked stretches driven at the best lap's pace, and leaves marked laps out of the lap-time spread;
the default lap is the quickest no mark touches. No marks reads exactly as before, so nothing is
pinned for older projects.

**Laps that do not count** (#554, `Sources/TelemetryKit/LapMarks.swift`). A whole lap the driver
left out — traffic, a flag, an off or a cut — is a `LapMark` (a moment inside the lap, in session
time, and a reason) on `TelemetrySession.lapMarks`, put there by whoever reads the session for
analysis: the Logbook's `readLaps`, the Coaching window (from the Logbook entry when the session
has one, else the project's `CoachingSettings.lapMarks`) and `onboard coach --leave-out`. Never
by the compile, so the video counts every lap. With marks, `LapDeltas.sessionBest`,
`SessionStats.bestLap`, the optimal lap (`TelemetrySession.countedSectors`,
`CoachingReference.optimalAnalysis`), the rolling lap (no window through a marked lap),
`ConsistencyStats` (neither the best its flying limit is measured from nor a flying lap) and the
default lap (`quickest(excluding:in:)`) leave those laps out. A corner's traffic mark (#571) leaves
its lap counting; telemetry and another car's log only suggest, and the window offers *Leave Lap 7
Out* beside a suggestion. No marks reads exactly as before.

**Traffic suggestions** (#572, `Sources/TelemetryKit/TrafficSuggestions.swift`). Read only when
`CoachingOptions.suggestsTraffic` (the Coaching window, `onboard coach --suggest-traffic`), once per
reference reading, from the session's complete laps no more than 50 % slower than the best (three
at least). Each corner of the reference owns the lap from the quickest lap's brake point for it to
the brake point for the next, as the corner table divides it. A corner is suggested on a lap for
either of two things: a *lift* — at least 20 m where the throttle is below half its range while
more than half the other laps are at 90 % of it or more, read at the same fraction of each lap and
counted to the corner where it ends (plus 10 m); without a recorded throttle, slowing by 0.1 g or
more where most others slow by less than half that — or a *slow corner*, its stretch taking at
least 0.5 s and twice the spread longer than usual, where usual and the spread (median and median
absolute deviation) are read from the quicker half of the laps, because traffic only makes a corner
slower and where half the laps were held up the median of them all is a held-up lap. A corner that
a mark covers a quarter of, or a dismissal (`TelemetrySession.dismissedTraffic`) half of, is not
suggested. The suggestion hangs on the lap's `CornerComparison.suggestion` and changes nothing
else: the corner is ranked and noted as before. Off-line detection and the video are in
[traffic.md](traffic.md).

**Another car's log** (#574, `Sources/TelemetryKit/CarsAhead.swift`). With a second session on the
same clock (`TelemetrySession.epoch(forSessionTime:)`), the gap is read every 0.2 s as how long ago
the other car passed the place this one is at: its trace over the last 1.5 s is searched for the
point nearest this car's position (within 12 m, the width of a line and GPS's error), so a lapped
car counts and one on another part of the circuit never does. Under 0.2 s is alongside, or the same
recording, and below 8 m/s is the pit lane or the grid; neither counts. Runs of following, bridged
across a second, of at least 2 s become `TelemetrySession.carsAhead`, and a corner a quarter covered
by one gets `.following(car:seconds:)` evidence, first in its sentence, without the three-lap
minimum the other signals need. The Coaching window reads every Logbook session at the same
circuit that began in the half day before this one ended (`LogbookReferences.sharingTheTrack`);
the CLI takes `--other-car`.

**The video** (#573, `Sources/MediaKit/VideoTraffic.swift`). The keyframe nearest each second of
the clip (within half a second; a GoPro writes one every second, so nothing else is decoded),
upright, cropped to the middle of the picture (15–85 % across, 12–62 % down) at full resolution,
letterboxed to 640 px and run through YOLOX-Nano (Core ML, FP16). Its raw head is decoded on
strides 8, 16 and 32, scores are objectness × class over COCO's car, motorcycle, bus and truck, with
non-maximum suppression per class at an overlap of half. A car close ahead is a box scoring 0.4 or
more, 30 to 600 px wide at 2,704 px (fractions of the width, so any resolution), centred in the
middle three-fifths, with its bottom below the top 30 %; the widest such box is kept per picture.
Readings are kept per file in Application Support, keyed by path, size, date and a detector
version. They are put on the session's clock through the project's syncs (the camera's and the
data's, chapters where they play) or, from the Logbook, by the clip's recording time; they become
`TelemetrySession.pictureSamples`. A corner gets `.inPicture(share:)` when at least half its
pictures have a car ahead and two of them come in a row (`pictureShare`, `picturesInARow`). The
compile and the renders never read it.

**Notes** are deterministic phrase templates filled from the numbers, in the units asked for
(km/h and metres, or mph and feet): a headline ("Turn 4: 0.31 s lost on entry"), the evidence
that applies ("Braked 18 m earlier than your best lap", "Minimum speed 4 km/h lower, 12 m later",
"Throttle 9 m later", "No pedal channels: brake and throttle points worked out from speed") and one suggestion per kind, phrased as
an experiment ("Try braking where your best lap did, 18 m later, with the same pressure, and see
whether the minimum speed comes up"). The reference is named the way the driver thinks of it:
"your best lap", "lap 5", "the rolling lap", "the optimal lap", or the other input's name. The
same lap gives the same note every time, which a test holds it to.

The corner detector's apex is the median of the samples within 5 % of peak curvature. The first
version of the plateau rule took a contiguous run from the first such sample and broke at the
first numerical dip, which put a constant-radius bend's apex a third of the way in when the
corners were found on a profile rather than a lap; the median is the middle of a plateau and the
peak of a point, and the track map's numbers did not move.

### As close as the GPS allows (#555)

`CoachingAnalysis.analyse` sets `CoachingOptions.distanceStepMeters` from the session's
`GPSQuality`: the position's own error and half the distance the car covers between two fixes at
speed, snapped up to a number a driver says (1, 2, 5, 10, 15, 20, 25, 50 m…). The brake-point,
slowest-point and throttle tolerances become at least that step, and `CoachingNotes.Formatter`
says distances as "≈ 25 m" with one closing line on why. `markGPSGaps` sets
`CornerComparison.gpsGap` on a corner whose read span a dropout overlaps, on the lap or on a
same-session reference: its brake difference is nil, so neither the classification nor the notes
use it, and the evidence says so. A session from a project saved at schema 6 or earlier has
`legacyExactDistances` and is read as before. The step comes from the lap's own session; a
reference from another session is assumed no coarser.

### Grip (#558)

`readGrip` reads each corner's `GripUse` on both laps against `CoachingOptions.gripEnvelope` —
the car's grip in like conditions, which the app fills from the logbook (`CarGrip.limit`) when the
session is one of its entries — or, without it, the envelope the two laps themselves reached. The
readings sit on `CornerComparison.lapGrip` and `.referenceGrip`, and the corner's detail shows them
as *Grip used* (mean, and peak) and *Braking to turning* (the least combined G between peak
braking and peak cornering). `CoachingNotes` adds two evidence lines when the lap did clearly worse
than the reference: *Braking stopped before turning: combined G fell to 0.25 g (your best lap kept
0.80 g)* when the lap's gap fell below `GripUse.Options.gapBelow` of the limit and the reference's
stayed 15 points higher (or had none), and *Used 60% of the grip through it against 80%* when the
lap used ten points less. For losses of the coasting, over-slowing and braking kinds the same gap
adds *Keep a little brake on as you turn in…* to the suggestion. Corner Callouts draw these, so a
session from a project saved at schema 7 or earlier has `legacyNoGripNotes` and says nothing of
grip.

**Recorded G that does not follow the car (#818).** In a project the recorded `lateralG` and
`longitudinalG` are whatever the user mapped, or the importer's choice when nothing is mapped.
Mapped to the wrong accelerometer axes, cornering fell in the envelope's accelerating direction,
where the reach is small, and a corner read more than 100% of the grip. A logger's own channels
can be off as well: on some laps of one session and not on others, as if it was still calibrating
or was moved in the car. So `GChannelCheck` sets each recorded axis of a lap against what the GPS
says on the same lap — `LapProfile`'s own derivation, longitudinal from the speed trace, lateral
from speed and the bend of the path — after smoothing the recorded trace as the derived one is.
Pearson correlation over the lap: longitudinal must reach
`GChannelCheck.Options.minimumLongitudinalCorrelation` (0.5) with its sign, since braking is
negative on every logger; lateral `minimumLateralCorrelation` (0.5) of either sign, since ISO 8855
loggers (RaceChrono) make a left turn positive. An axis the GPS shows less than `minimumSpreadG`
(0.05 g standard deviation) on is not judged. On the synthetic circuit the right channels correlate
above 0.9 and swapped axes, a reversed longitudinal sign or an unrelated channel fail. When either
the lap or the reference fails, both are read with `LapProfile.readingGFromGPS()` — grip, peak
braking, brake and throttle points taken from G — so a card never sets a wrong channel against a
right one, and the analysis carries `CoachingWarning.gChannelsDoNotFollowCar(mappedByUser:)`.
`mappedByUser` is true when a mapping the user made — the input's, the project's or the global one —
sends a column to either attribute (`TelemetrySession.mappedByUser`, set by the project's import);
only then do the words ask for Map Attributes and the window show its button, which opens on the
session's car (#932), or on the video's file when that does not follow the Logbook (#933). Otherwise they say a
logger's own G can be off while it calibrates or after it is moved. Consistency and the
traffic suggestions check each lap the same way. The thresholds are `CoachingOptions.gChannels`. A
session from a project saved at schema 11 or earlier has `legacyMappedGUnchecked` and reads its
mapped G as before. The video's G plot still draws what is mapped (#817).

**The limit is learned the same way (#828).** Grip use is read against an envelope, and every
envelope learned from a session reads each lap's G as above: `GripEnvelope.measure(_ session:)`
passes each complete lap through the check, so a lap whose recorded G does not follow the car gives
the G the GPS says, and the others give what was recorded. Before, the envelope took every lap's
recorded G as it was, and a session whose logger was off on some laps taught the car a limit with
braking where accelerating should be, which Coaching then held laps read from the GPS against. Laps
are checked one by one, not the session as a whole, because a logger's own G has been seen to fail
on some laps and pass on the rest. Three readers learn it:

- **The Logbook's limit for the car** (`GripRecord`, then `CarGrip.limit`): each entry's envelope,
  and its best lap's G kept for Trends, are read so. Entries keep the measurement they were read at
  (`LogbookEntry.gripMeasurement`, 2 since #828, 3 since #830); one read earlier that showed grip is read again from
  its file, once, off the main thread after the Logbook loads (`LogbookModel.readFiguresAgain`,
  `LogbookReferences.readFiguresAgain`), with no step of Undo. One whose file cannot be found keeps
  its grip and is tried at the next launch.
- **The Analysis window**, for a session the Logbook does not hold, measures that session the same
  way, following its project's `legacyMappedGUnchecked` as Coaching does.
- **The Grip Used attribute** (`GripEnvelope.gripUsedChannel`): on a lap that fails the check, each
  sample is the G the GPS says at that moment, interpolated from the lap's profile, and the session's
  own envelope is learned from those. It is drawn into videos, so a project saved at schema 13 or
  earlier has `legacyGripUsedUnchecked` and reads every sample as recorded, as it did. Every import
  builds this channel, so the check's cost is held to the file's: a lap whose distance channel
  claims more than 200 m between samples (`GripEnvelope.isAffordableToCheck`) is damaged data and
  keeps its recorded G unchecked, and no lap profile is gridded past `LapProfile.maximumGridPoints`
  (2,000 km at 2 m) for any reader. A corrupt distance once made an import step through a lap two
  metres at a time without end.

**Left and right are the same way round for every logger (#830).** Loggers disagree on the sign of
lateral G: `ChannelRole.lateralG` and G from the GPS count a right turn positive, ISO 8855 loggers
(RaceChrono) a left one, and the importers keep what the file says. The envelope has left and right
cornering in sectors of their own, so grip settles it where G enters grip, never in an importer and
never by format: each lap's recorded lateral G is measured against the bend of its GPS path (the
sign of `GChannelCheck.lateral`, when it clears `minimumLateralCorrelation`;
`LapProfile.lateralGConvention`, a `LateralGConvention`), a lap that cannot say takes the way most of its session's laps
that can say count (`GripEnvelope.lateralGConvention(in:)`, over the laps `isAffordableToCheck`
lets through), and a session none of whose laps can
say is read as it is. A lap that counts a left turn positive is mirrored, so everything grip learns
or compares counts a right turn positive:

- `GripEnvelope.measure(_ session:)`, `lapsReadForGrip` and `readForGrip` (through `readingG`),
  so `GripRecord`'s envelope and best lap, and so `CarGrip.limit`, which merges a car's sessions.
  Before, a left-positive session learned the mirror image of the same driving, and a car with one
  such session and one read from the GPS was credited with its better side both ways.
- Coaching's grip notes (`CoachingAnalysis.analyse`, `readGrip`): the lap and the reference are
  each turned right positive before they are read against the limit (`ReferenceReading` keeps the
  reference's way, by its own session's laps only when it is one of them). Before, a lap read from
  the GPS in a left-positive session was read against that session's mirrored limit, and on the
  stadium fixture used more than three times the grip it did.
- The Analysis window's friction circle draws each lap's points as recorded, as the Lateral G
  channel is shown everywhere else; the dashed line is drawn the way the reference lap counts a
  turn, and each lap's spoken share of it is read the right way round (`LapAnalysis.Trace.lateralG`,
  `GripEnvelope.drawn`, `GripTarget.mostUsed(_:drawn:)`).

The Grip Used attribute is the exception: it is a share of the session's own envelope, which is the
same whichever way round both are read, so it keeps the session's own way (a lap read from the GPS
is turned to match the session's laps that follow the car) and a saved project's video renders as it
did. Coaching's grip notes reach a video too, in a Corner Callout, read there against the envelope
the two laps reach: the same either way within one session, but a lap set against one of another
session whose logger counts the other way reads differently. So a project saved at schema 14 or
earlier has `legacyGripTurnsAsRecorded`, and Coaching without a car's limit reads each lap's
lateral G there as recorded, as it did. Against a limit (`options.gripEnvelope`, which only the
Coaching window sets; a render never does) both laps are read right positive whatever the schema,
as the limit is learned. What
a gauge, a plot or the G-G overlay shows of Lateral G is unchanged.

Entries measured at 2 are read again once, as above. Until one is, its grip is left out of
everything that sets sessions against each other (`LogbookEntry.currentGrip`: the car's limit, a
best lap's share of it, Trends), since its envelope may be the mirror of the others'; a car whose
every session waits has no limit until one is read, and Coaching reads grip against the envelope the
two laps reach. An entry whose file cannot be found waits, left out, until it is.

## On the command line (#320)

`onboard coach <file|project> [--lap N] [--reference best|rolling|optimal|lap:N] [--units metric|imperial] [--all] [--json]`
(`Sources/OnboardStudioCLI/Coach.swift`) runs the analysis without the app: the headline, the top
three opportunities as notes, the corner table and the warnings, or the whole `CoachingReport` as
JSON (`Sources/TelemetryKit/CoachingReport.swift`: words and numbers, never samples). Without
`--lap` it reads the quickest lap that is not the reference, so the comparison has something to
say; the last complete lap, the obvious default, is usually the cool-down lap. A project is read
through `ProjectCompiler.load`, so it carries the project's sectors and corner names. This is how
every later piece is checked against the real sessions before it reaches the window.

## In the app (#321, #322)

A **Coaching window** beside the document (`Sources/OnboardStudioApp/CoachingWindow.swift`,
Session ▸ Coach…, ⌃⌘C), built in #321: a *Lap* picker and a *Compared with* picker (this
session's best, rolling and optimal laps and its other laps, then each other data file's laps);
the headline; the top three opportunities as cards with a *Show Me* button that moves the
playhead to where braking began for that corner on the lap being read; and the corner table,
sortable by any column, whose selection moves the playhead to the corner's turn-in. The words and
the table cells are the ones `onboard coach` prints (`CoachingRows.swift`), so the two never
disagree. The analysis runs off the main thread and is re-read when the lap, the reference or the
data changes. The window follows the front document through `ActiveEditor`, as the attribute
window does. Its choices are the session's, kept on its Logbook entry (#937, below), so they come back on reopening and each
change is one undo step ("Change Coaching Lap", "Change Coaching Reference") of the window's own undo
manager. Only for a data file with no session do they live in `Project.coaching`: then the window registers itself
(`DocumentWindowTag`) and `UndoMenuState` names and performs the document's undo while it is key;
the editor is published to the menu bar from the window too, so the Video menu applies.

Without a choice the lap read is the lap at the playhead when it is complete and not the
reference, else the quickest lap that is not the reference. Units follow the app's speed unit:
mph gives mph and feet, anything else km/h and metres; *Automatic* follows the region
(`CoachingUnits.following`, #464), except in a project saved before schema 3, whose notes stay
metric as that build wrote them.

The selected corner's **detail** (`CoachingDetail.swift`, #322) sits beside the table: the time
lost per phase as bars, both laps' readings side by side with where each came from, and the two
lines through the corner drawn in a `Canvas` from the profiles' positions — the lap's at the
aligned distances, so a lap from another session draws at the right place — with the brake points
and slowest points marked, north up, in metres about the reference's apex.

Where the circuit's definition has edges (#918), the lines lie on the road between them. What is drawn is
worked out by `CornerPicture` (TelemetryKit), which `CornerLinesView` only draws, in the detail and in the
walkthrough, as large as its box takes by one scale (`CornerPicture.fit`), clear of the scale bar. The road is a `TrackModel`, built by the function Replay builds its own with
(`ReplayModel.road`), along the session's best lap whichever lap is read, once for a session and again when
a track definition changes or the laps are cut elsewhere (`CoachingRoadReading`, `lapsFingerprint`). Its widths
are not what is drawn: they go out to laps that drove together beyond an edge, and are held in round a tight
bend. Each sample carries the real edges themselves (`TrackModel.Sample.leftEdge`, `rightEdge`), and the
picture draws those, so a line can cross one; an uncertain edge is dashed, and where there is none nothing is
drawn, because an estimated width beside a line would be read as room that was left. The words hold to what
GPS can say. A line is one to three metres off against the edges, or as far as the session's own GPS was
measured to be (`GPSQuality.precisionMeters`) where that is worse. VoiceOver is told the room at the apex and
the exit only where the GPS is no worse than three metres, the room is more than that, the edge is sure and the
lap was on the road or near it. On a session rated Poor, by the thresholds in Settings, no road is drawn: the
app gives no corner advice as sure there, and how much road was left is less sure than any of it. The coaching sheet has no corner pictures, so it has no road.

*Compare in Video*
calls the existing Compare Laps with the corner's span as the range (one undo step, "Compare
Laps"), so the export is the corner's video; it is offered only when the reference is a real lap
with a camera, because a rolling or spliced lap has no single picture until #328.

A window rather than an inspector section because a corner table needs width and the inspector is a
column (#192, `.claude/rules/appui.md`); rather than a sheet because it exists to drive the preview.
What stands above the table is as tall as its words, and taller beside a corner's detail, so it scrolls where the window
has not the room, and the table keeps its header and two rows and a part (`CoachingAdvice.swift`, #1077).
The chosen reference is saved in the project (`Project.coaching`, optional, so no migration) and
changing it is undoable; the selected row is view state.

The GPS caveat is stated where the lines are drawn: lap-to-lap spread is about a metre and absolute
accuracy one to three, so two lines are a relative comparison, never a measurement of where the car
was on the tarmac.

## In the video (v0.30.0)

**Every lap, read once per compile.** The window reads one lap; a video plays them all. A
`CoachingTrack` (`Sources/TelemetryKit/CoachingTrack.swift`) reads every complete lap of a data
input against the project's coaching reference — the reference's corners and the session's
consistency read once and shared, so thirty laps cost thirty profiles rather than nine hundred —
and answers, at any moment, which lap is being driven and which corner is in play: the one being
driven, else the next one from a lead time before its brake point, else the last one for a hold
time after its end. `ProjectCompiler.load` builds one per data input (`MediaKit/CoachingTracks.swift`)
when anything in the project draws from it (`Project.needsCoaching`), off the main thread and reused
across compiles while the inputs, their sessions and the reference are unchanged, and
`RenderPlanner` hands it to each renderer through `ObjectContext.coaching`. The notes are written
in the app's speed unit, the same reading the window makes; the callout re-words its own card in
the object's resolved unit, so an object pinned to mph says feet.
A Script object reads the same track as `data.reference`, `data.corners` and `data.coaching`
(`Sources/Scripting/DataBridge+Coaching.swift`, documented in `docs/scripting.md`) — the corner in
play with both laps' metrics and the callout's own words — so a user can draw a callout the
built-in object does not offer; the compile reads the track when the script mentions them.

**The video's own comparison** (#937). `Project.coaching` is what the video draws, and it is set where it is drawn:
`VideoComparisonSection` stands in the inspector of every object whose kind `comparesLaps`, and `VideoComparisonControls`
with a lap to choose in the debrief's sheet and with the corner clips, which are read again once the choice has been
compiled (`EditorModel.comparisonIsRead`). The menu is `ComparedWithPicker`, the Coaching window's own. A video made from a
session, or one whose first data file proves to be a session's, begins with that session's `lap`, `reference` and
`alignByPosition` (`Project.beginComparison(of:from:)`) and shares nothing with it afterwards; the marks are not copied. That is done where the
file takes the session's laps (`EditorModel.setUpLaps(of:)`), as the choices go by their numbers. So it is not done where the
Logbook does not know what timed the laps, or cannot read the circuit's definition; nor for a file that was not added from
the Logbook while files are not entered there automatically. Such a video begins with the session's best.
There is one comparison for one data file: for an object on another, the inspector offers to change over rather than doing
it unasked, as the marks kept with it would go. The Coaching window with a video in front still reads and writes the same
field. Tests: `VideoComparisonTests`, `CoachingSettingsTests`, `VideoComparisonUITests` (J109).

**Corner Callout** (`RenderKit/CornerCalloutRenderer.swift`, #323): the card for the corner in
play — the headline coloured by loss or gain, the evidence, what to try wrapped to the card's width,
the headline shrunk to fit rather than clipped. With no session at all (a template's picture) it
draws an example card. Golden `corner-callout-turn1.png` on the committed coaching fixture.

**Track Map** (`RenderKit/TrackMapRenderer+Coaching.swift`, #324): four options, all off by
default so a saved map draws as it did. The reference's line is the coaching reference's profile
positions, dashed. Colour by delta paints the lap being driven over the outline in runs where the
delta grew or shrank by more than 0.03 s over 20 m, leaving level stretches to the plain line.
Brake marks are a circle at the brake point and a square at the slowest point for both laps. Follow
builds a projection over the corner's time span (brake point − 60 m to exit + 60 m) and frames it;
the cached trace image is keyed per lap and per followed corner, so the first frame of each pays
and the rest are a blit.

**Graph ghost** (#325): a lap-axis graph's ghost can be the coaching reference. The reference is a
profile on a distance grid, which is what the lap axis plots against, and its channels are stored
canonically as the session's are, so the same display conversion applies; a channel the profile
does not carry (an OBD temperature, say) has no ghost rather than a wrong one. Older files keep the
best lap.

**The spliced lap as a picture** (#328, `LapTimeWarp(lap:in:sync:splice:in:comparedSync:)`):
Compare Laps' compared side can be the fastest rolling lap or the optimal lap of the same data
input (`LapComparisonSettings.comparedSplice`). The warp maps the lap playing by fraction onto the
splice's distances and takes each distance back to its source lap through the profile's pieces
(`Piece.sourceFrom`), with a pair of knots a hair apart at every seam so nothing is interpolated
across a join; `insertWarped` already cuts the picture at every knot and never inserts before the
end of what it has, so a jump back in session time is just another cut. The Coaching window's
Compare in Video now offers it for those references.

**Compare Corners** (#326, `MediaKit/CornerExports.swift`): `ExportRange.eachCorner` writes one
file per corner of the coaching lap, each from two seconds before its brake point to two seconds
after it, in the project's own layout — so with Compare Laps and a Corner Callout it is the
side-by-side corner with the note on it. The corners come from the coaching track (read at
compile when the range asks for it, or on demand for the sheet's preview of the files).

**Slowed braking and a held sight picture** (#360, on the retimes of #442):
`ExportRange.eachCorner(onlyOpportunities:retime:)` carries a `CornerClipRetime`, and each
`CornerExport` its own `retimes` in project time (`ProjectCompiler.cornerRetimes`):

- the lap's brake point (`phaseStart`) to its slowest point (`apexDistance + minimumSpeedMeters`)
  at `brakingRate`, only when the lap braked for the corner;
- a hold of `referenceHoldSeconds` at the moment the lap reaches the *distance* at which the
  reference braked (`comparison.reference.phaseStart`), only when the reference braked and only
  inside the clip. It is the same spot on the circuit, so it reads with or without Compare Laps;
  with it, both pictures stand at that spot. Distances are each lap's own, which on one circuit
  agree to about a metre within a session (`docs/tracks-and-sectors.md`).

Each retimed file is compiled with its retimes (`compile(_:adding:)`) and exported over its range
in project time; the export maps it to output time. `nil`, as every export saved before has, plays
at speed; the sheet starts a fresh choice at `.standard` (0.5×, 1 s). The Debrief keeps its corners
at speed.

## Across the logbook (v0.33.0)

**Logbook sessions as references** (#352, `MediaKit/LogbookReferences.swift`):
`CoachingSettings.Reference.logbook(entryID:lap:)` names a logbook entry; the window lists the
sessions at the same circuit key as the lap being read (`LogbookDerived.circuitKey`, the one the
logbook files under), less the session itself by content hash — the personal best among them and
the last visit first — and reads the chosen one in once (`LogbookModel.session(for:)`), then runs
the two-session analysis by position exactly as for another input's lap. The compile
(`CoachingTracks`) and `onboard coach --reference logbook:pb|last|<date>` read the same entry
from `ProjectCompiler.logbookDirectory`. A session the logbook has lost falls back to the session
best rather than failing the render.

## Between sessions (v0.31.0)

**Next-session plan** (#330, `ProjectModel/NextSessionPlan.swift`): `NextSessionPlan.suggested(from:)`
takes the top opportunities as `PlannedExperiment`s — the corner's label and the note's suggestion,
nothing reworded — and the driver edits them in the Coaching window's Plan for Next Time section or on
the circuit's card. `TrackDefinition.plan` keeps it, one for each circuit and configuration, and
nothing else does (#937): `CoachingSource.planKey` says which circuit, from the session's Logbook
entry, else from what the video has for its file, and is `nil` where there is none to keep it for, or
for a course set out for the day. Every change goes through `LogbookModel.savePlan`. It is a step of the
Coaching window's Undo — the video's, where the window has one, in an undo group of its own, which is counted
back so that the video is not left with a change to save — and of the Logbook window's. `PlanSteps` keeps the two in
order: a step taken back in one is dropped from the other, and so is one from before a change that
the other window made. Redone in one window, it is no step of the other while that has something of
its own to redo, which a new step would take away. `Project.plan` is what a project from before #937 has; it is read, shown while the circuit
is not known, and never written.

**The plan of an old video** (#937). `Project.planQuestion(circuits:)` says whether it is to be asked about: the circuit has
no plan, or one with an earlier `made`. A bar above the preview asks (`OldVideoPlanBar`), after the questions about the
data's processing and line-up. The circuit is the one the Coaching window has for the video (`ProjectCoachingSource.planKey`),
and nothing is asked before the Logbook, and with it the circuits' plans, has been read (`EditorModel.readPlansForQuestion`,
which reads it only for a video that can be asked). **Save to the Circuit** goes through `savePlan` like any other change of
a plan. The answer is `Project.isPlanAnswered`, a record that Undo keeps. Tests: `PlanQuestionTests`,
`CoachingPlanTests`, `PlanQuestionUITests` (J108).

The plan's date is whole seconds, because the track library writes
ISO 8601 and a plan read back must still equal the one that was made.

**Lining up two laps of one session by position** (#333): the window's *Line up by position*
toggle sets `CoachingSettings.alignByPosition`, which the window, the compile (`CoachingTracks`)
and `onboard coach --align position` turn into `CoachingOptions.alignment = .byPosition` — the
matcher Milestone A built for another session's lap, now a choice for one session. Off by default
and absent in older settings, so nothing already read reads differently. Disabled for another
file's lap, which is always matched by position.

**Line spread** (#334): the track map's `showLineSpread` draws every other complete lap of the
coaching track (`CoachingTrack.analyses`, each lap's profile) under the outline in `spreadColor`,
the quickest of them at full alpha and a little wider (`TrackMapRenderer.drawSpread`); the Coaching
window's corner detail draws the same laps through the corner, read once with the analysis. Whole
laps, not just the corner: with *Follow the corner in play* the framing does the cropping, and on
the straights the whole-circuit spread is itself the picture. Same-session laps are placed by
distance, which is the premise of the whole comparison.

**Coaching sheet** (#331, `ProjectModel/CoachingSheet.swift`, app `CoachingSheetExport.swift`): the
reading as a page — `CoachingSheet` holds the headline, the top opportunities, the corner rows,
the plan and the reference lap's outline scaled into a unit square with each corner's apex marked,
and writes itself as Markdown; the app draws it as US Letter through `ImageRenderer` into a PDF
context, black on white regardless of appearance. The items live in the File menu through a
focused scene value the Coaching window publishes while it has a reading, so they exist only when
there is something to export. `onboard coach --markdown` prints the same Markdown.

**Narration** (#335, `MediaKit/DebriefNarration.swift`): with *Read the notes aloud*,
`DebriefNarrator` speaks each card's text and each corner's headline-and-suggestion through
`AVSpeechSynthesizer.write` into Core Audio files, the plan is refitted so a card plays at least as
long as its words, and `MovieStitcher` lays the voices on a track of their own at each piece's
start, ducking the clips' sound to 30 % while a voice speaks (`AVMutableAudioMix`). A mix cannot
pass through, so a narrated debrief is encoded once more by `AVAssetExportSession`; the silent one
still passes through untouched. Off by default; the toggle is disabled on a Mac with no voice.

**Coaching Debrief** (#327, `MediaKit/Debrief.swift`, `DebriefExporter.swift`): Video ▸ Export
Coaching Debrief… writes one video from a `DebriefPlan` — a title card (track, day, best, optimal
and fastest rolling lap, and how far behind the reference the lap read finished), the top
opportunities of the coaching lap as `CornerExport` clips in the project's own layout, and a
closing card with one suggestion per corner from `CoachingNotes`. Each card is one frame drawn by
the project's text objects (`CardWriter`, which wraps the lines itself since the text renderer does
not) and written for its length with the export's codec; each clip is an ordinary range export;
`MovieStitcher` joins the pieces in an `AVMutableComposition` and writes them through a
passthrough export, so nothing is encoded twice. The **Coaching Debrief** template is the layout
the clips are meant to have. The CLI's `--debrief` does the same.

Still to come: the
reference line, gain/loss colouring and brake-point markers on the Track Map, all off by default
(#324); a choosable graph ghost (#325); per-corner comparison clips with the better lap's brake-point
frame held as a sight picture (#326); a Coaching Debrief template and export (#327); the spliced
optimal lap as a picture (#328); corners and the comparison on the scripting bridge (#329).

## Between sessions (v0.31.0)

A next-session plan of three experiments kept with the circuit's track definition (#330); a
printable one-page debrief with the map (#331); per-corner trends across visits (#332); position
alignment for two laps of one session that took different lines (#333); a line heat map (#334); a
spoken debrief (#335).

## The window reads the session (#396, v0.34.0; #937)

The window reads a `CoachingSource` (`Sources/OnboardStudioApp/CoachingSource.swift`), and there are two:

- `LogbookCoachingSource` is one Logbook entry, and what the window reads whenever there is one, from the Logbook or from
  a video: its file read once through `LogbookModel.session(for:)`, a stand-in `Input` whose id is the entry's, and the
  choices kept on the entry as `LogbookEntry.coaching` (a `CoachingSettings`). A video open on the session (`editor`)
  gives the picture and nothing else: the playhead, Show Me, Compare in Video, the search for traffic in its picture.
  Its laps may be its own, so a lap is found in it by when it was driven (`lapInVideo`), not by its number. When the
  Logbook cannot find the file and the video can, the video's reading of it is used.
- `ProjectCoachingSource` is a data file of a video that the Logbook has no session of, or that was relinked to another
  file than its session's (`mappingDetached`). It works as the window did before #937: the choices are `Project.coaching`,
  through an undoable edit of the project. `ownVideo` is that video, and nil for a session.

Before #937 a video and its session each had a copy of the choices, and which of the two the window showed depended on how
it had been opened. `Project.coaching` is now what the video draws: a new video begins with the session's
(`Project.beginComparison(of:from:)`) and keeps its own, chosen in the video's inspector. The
traffic marks are the session's alone, and a video follows them with a copy, `DataInputSettings.sessionTraffic`, as it
follows the laps (#934): `EditorModel.followTraffic()` takes them at the start of every compile, `trafficDue` starts one when
they change, and the file alone draws what it did. `legacyOwnTraffic` (schema 26) keeps the video's own marks for a project
saved before.

**The traffic marks of an old video** (#937). `Project.trafficQuestion(entry:)` is due once the video's marks and the session's
differ, which for two with none is when the first corner is marked. While they are the same the video is not made to follow:
a later mark would then change a saved video that nobody was asked about. `OldVideoTrafficBar` asks, after the plan's question.
**Use the Session's** is a step of the video's Undo. **Save to the Session** (`LogbookModel.takeMarks(of:lapsAreIts:on:)`) is one of
the Logbook's, which puts back only marks that are still as they were saved, and the video follows as a step of its own. The
session takes the video's lap and comparison when it has none kept, and laps left out in the video, which are read as in its own
table (`readLaps(of:)`), so that needs its file (`EditorModel.saveTrafficToSession`). Laps left out are asked about on their own
where the corners are the same. The answer is
`Project.answeredTraffic`, a record that Undo keeps. Until the video follows, `OwnTrafficNote` says so beside the mark in
Coaching and beside **Compared With**, with the same two buttons. Tests: `TrafficQuestionTests`, `VideoComparisonTests`,
`TrafficQuestionUITests` (J110).

A choice is a step of the Coaching window's own undo manager (`LogbookModel.saveCoaching(_:of:name:undo:)`). It puts back the
entry's `coaching` alone, so an edit made in the Logbook meanwhile stays; and it puts back nothing once the session's laps have
been timed again, because the numbers would stand for other laps. When the choices are changed from outside the window (a video's
Save to the Session, its Undo, laps timed again) the session's steps are dropped from the window's Undo (`CoachingSteps`), so that
Edit ▸ Undo names none that would do nothing. The stack is cleared when the window turns to another
session, closed in between or not (`CoachingTarget.keepUndo(_:of:)`). Compare in Video changes the video, so the video comes
forward and its Undo takes that back.

`CoachingTarget.shared` says what the single Coaching window shows, and hands back the same source while that is the same: the
Logbook's **Coach…** asks for a session, **Session ▸ Coach…** in a video for the front video's. It is the pattern `ActiveEditor` set,
rather than a value-keyed window group that would change restoration. **Make a Video** stands where Compare in Video does while
no video of the session is open: it opens a project from the session (data file, clips, the last template used;
`LogbookOpenRequest.then = .coaching`). A project open on the session is found rather than made again (#462):
`ActiveEditor` keeps every project that has been the active one with its window (`EditorWindowLink`), and
`ActiveEditor.editor(coaching:)` returns the first whose coaching input is the session — `LogbookEntry.isSession(of:at:)`: the
entry the input remembers, else the same file, for a project that entered nothing in the logbook or has not finished loading
— and whose window is on screen or in the Dock. A project that holds the session among other data files and reads another is
not the session's project. The sheet export is `CoachingSheetExporter`, called through a `CoachingSheetAction` focused value so
File ▸ Export Coaching Sheet needs no editor. The CLI did this from the start: `onboard coach session.csv`.

## Measurements

Filled in as each piece lands and is run against the reference Sonoma session (local only, never
committed).

- **The reference Sonoma session through `onboard coach`** (RaceChrono v3, 93 Hz, 8 complete
  laps, best 1:56.88): 12 corners, as the detector always found. The **fastest rolling lap is
  1:55.81**, spliced from laps 3 and 2 across the line — 1.07 s quicker than the best timed lap,
  which the app had never shown. The optimal lap with four corner-aware sectors is 1:54.52
  (laps 2, 3, 3, 6). Lap 2 (1:56.90) against the best lap: 0.01 s behind over the lap but ±0.6 s
  by corner, the top three being Turn 12 (0.63 s, exit: braked 22 m earlier, coasted 0.49 s
  longer), Turn 7 (0.46 s, exit: 12 km/h slower at the minimum) and Turn 8 (0.43 s, braking:
  braked 12 m earlier). Across the five flying laps, brake points spread 2–8 m at Turns 1, 2, 3
  and 5 and 15–51 m at Turns 7, 8, 11 and 12. Analysis time is lost in the noise next to the
  import: a debug build takes 6.2 s to import the file alone and 5.7 s to import and analyse it.
- Corner metrics on the synthetic fixture (`Tests/TelemetryKitTests/CoachingFixture.swift`: 40 m/s
  straights, a 0.41 g stop to 15 m/s at the apex): brake point within 1 m of the construction from
  recorded pedals and within 3 m from the speed trace; minimum speed within 0.2 m/s; the time lost
  in the four phases sums to the corner's loss to 1 µs. The Sonoma numbers come with #320.

## Deliberately not doing

- **Real-time in-car coaching.** Audio cues or lights while driving need a live GPS feed and a
  different application; Garmin Catalyst, Apex Pro and the phone apps do this. Everything here is
  after the session.
- **A language model writing the debrief.** The notes are rules over measured numbers: the same
  answer every time, testable against fixtures, no network, no key, nothing leaves the Mac.
- **Treating two GPS lines as truth.** The offset between two lines is shown, with the caveat,
  because it is useful relatively; it is never turned into "you were 1.4 m off the apex".
- **An absolute grip score** (Apex Pro's). It needs a vehicle model the data cannot supply.
