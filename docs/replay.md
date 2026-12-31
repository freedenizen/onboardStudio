# Replay: laps in 3D

*Milestone v0.35.0 (GitHub milestone #15). Issues #413–#416.*

## The gap

Every lap the app knows is a line on a flat map and a row of numbers. A driver with three laps
of their own and one of a friend's has the Coaching window's corner table and the track map's
dot, but nothing that lets them *watch* the laps race each other round the circuit. The
reference that prompted this is [race.ngoansx.com](https://race.ngoansx.com/): a three.js replay
in a browser that draws the circuit as a road with kerbs over its elevation, paints every lap's
line on the tarmac in its car's colour, moves simple cars with name labels along their laps in
one replay clock (all laps start together; the standings show each car's lap time and gap),
and offers chase, trackside, above and in-car cameras, a scrubber and "go to turn N". Its
per-track data file says what it is built from: one reference lap's GPS resampled every 4 m
into local metres, elevation, a half-width per sample, kerb flags and a turn table — nothing
from a map. Everything it needs the app already had, except the 3D drawing.

Decisions (2026-11-04): a window first and a video object later; any laps from any logbook
sessions; SceneKit; a road from the session's own GPS over a plain ground, no tiles, no network.
(#918 has since changed the last of these: where a circuit has them, the road is drawn at its real edges and its
aerial photo is the ground, as the next sections say.)

## The track as a road (#413)

`TrackModel` (`Sources/TelemetryKit/Replay/TrackModel.swift`) is built from one lap's
`LapProfile` — the home session's best lap — and every complete lap of that session, which measure
where the road is whether or not they are shown:

- **The plane.** Metres east and north of the track's centre (the mean of the reference's
  positions), with the constants `PositionMatcher` and `LapDetector` already use, so a gate, a
  line and a road agree; `coordinate(at:)` goes back.
- **The line.** The reference lap's position every `stepMeters` (4 m) round the loop,
  with its heading, as a closed loop whose last sample is one step short of the first.
- **Elevation.** The reference's altitude channel (`ChannelRole.altitude`, which RaceChrono,
  RCZ, GPX, FIT, GoPro GPMF, VBO, TCX and NMEA all fill and nothing read before) smoothed over
  80 m round the loop — GPS altitude wanders by metres — then levelled so the lap closes on
  itself and lifted so the lowest point reads as 0. `hasElevation` says whether up means
  anything; a logger without altitude gets a flat road, not a guess.
- **Width, by estimate.** Where the circuit has no real edges (next): the best lap is a racing line and not the middle of the road, so a sample has a width
  to its left and another to its right (#917, `TrackModel+Edges.swift`). They come from three things:
  - *What was driven.* `PositionMatcher.match` gives how far right or left of the line every lap ran at
    each point. From the furthest left to the furthest right that at least one other lap came within
    2 m of, with the line itself and 1.4 m either side for half a car, is the corridor that must be
    road. So one lap by itself across the runoff is not road, in a session of three laps or of
    thirty, except for the 2 m in which it is leaving the others or joining them again. Of two laps
    nothing says which is the odd one, so both count.
  - *How wide a circuit is.* One width for the whole lap, as circuits state it: 12 m, the FIA's least
    for a new permanent circuit, or the corridor's own width (the 90th percentile of it round the lap)
    where that is more, up to 16 m.
  - *Where a racing line runs.* 0.15 of the way across from the outside edge where a corner begins and
    ends and 0.85 at its apex, from `CornerDetector`'s corners on the line, moving evenly between those
    places and along the straights; the middle of the road on a lap with no corners.
    The inside edge of a corner is the outside edge of a corner the other way, so with one coming a line
    has no reason to leave it: it holds that side until it turns in. The nearer the next corner, the
    less the exit runs out: next to it not at all, at 100 m to the middle of the road, and from 200 m
    on as if the corner stood alone.

  The road is that width in that place, moved the least that puts the corridor on it, or the
  corridor itself where the laps spread wider. Each edge is smoothed over 20 m, and the inside edge
  of a bend is never further from the line than 0.8 of the bend's radius (a ribbon wider than that folds
  over itself). Every figure is a field of `TrackModel.Options`.

  **What this cannot know.** The laps say where the road must be and never where it ends. Laps that
  run alike do not show how wide it is, so most of the width is the 12 m assumed; what they and the
  corners settle is where that road lies about the line. A straight driven down one side looks no
  different from a straight driven down the other. Laps of other sessions are shown on the road but do not measure it,
  since each session's GPS has an offset of its own.
- **Width, at the real edges** (#918, `TrackModel+KnownEdges.swift`). A circuit's definition can carry
  the left and right edge of its tarmac as places in the world
  (`TrackDefinition.edges`, [formats.md](formats.md#track-definition-onboardtrack)). Where it does, the
  road ends there: a sample's width to a side is how far along its perpendicular that side's edge is.
  The app measures them from the circuit's aerial photo and **Track Edges…** puts them right (below); a file
  may bring them too. A sample also carries the real edges themselves (`leftEdge`, `rightEdge`), apart from the
  widths, which laps can widen and a tight bend hold in: Replay draws the widths, the corner pictures in
  Coaching the edges ([coaching.md](coaching.md)).
  - *The right piece of edge.* A circuit runs back beside itself, 15 m off at a hairpin, so the nearest
    edge need not be this road's. The edge is in driving order, so it is walked in step with the lap:
    looked for within `edgeReachMeters` (40 m) of the line, going the lap's way, and as far on from the
    last place as the lap has come since, give or take the same 40 m. The walk is begun from 24 places
    round the lap and the one that stays with it longest and nearest is kept.
  - *An edge that is not this lap's.* A side has to be in driving order and on its own side of the line.
    That is decided once for the whole side, before any walk. Each step of it has a say, by its length,
    when the nearest piece of line going its way and the nearest going against it are more than a road's
    width (12 m) apart; a step between two legs of the circuit may be either's and has none. A side that
    runs against the lap, or lies mostly across the line from where it should, is not used at all and is
    the estimate everywhere. Judged piece by piece it would be used: where the circuit runs back beside
    itself, the next leg's edge listed the wrong way runs with this leg. How much of the lap a side
    covers does not count against it, and one with nothing to tell it by is taken at its word.
  - *Where an edge is not known* — a gap in it, or none in reach — that side is the estimate above, and
    the two are blended over 20 m of the estimated part, so the road has no step and the known part is
    not touched.
  - *Real edges are not tidied.* Neither the 16 m cap nor the 20 m smoothing applies to them: a road is as
    wide and as abrupt as it is. One limit is for damaged files, 30 m a side.
  - *The car stays on the road.* Where two laps or more, within 2 m of each other, went beyond an edge
    (less 1.4 m for half a car), the road is widened to them there. One lap by itself moves nothing, in a
    session of two laps too: a measured edge is better evidence than it is. A line outside the edge, by the
    GPS or with a wheel on the kerb, still has 1 m of road on that side.
  - The inside of a tight bend is still held to 0.8 of its radius, last of all.

  `ReplayModel` reads the edges of the home session's circuit *and configuration* and keeps the road for
  as long as the session and the edges are the same; a definition saved or removed while the window is
  open builds it again if its edges changed.
- **Measuring the edges** (#918, `MediaKit/EdgeMeasurement*.swift`). `EdgeMeasurement.measure` takes the photo's
  pixels, the box they cover and the laps driven there, and gives `TrackEdges` or the reason it has none. It works in
  metres either side of the best lap (`EdgeOffsets`, at the same stations every 4 m as the road's samples).
  Every figure below is a field of `EdgeMeasurement.Options`.
  - *Whose laps* (#956, `EdgeMeasurementPlan.sessions`, `EdgeMeasurement.Laps`). They are measured along the best lap at
    the configuration, the one Track Edges… draws, so its "from the line" is the line they were measured from. The
    flying laps of every session there, the 12 newest and the best lap's where it is an older one, say what
    tarmac looks like and where the car went. A flying lap is a complete one with a complete one just before: a logger
    calls the lap out of the pits complete, and the out-laps of several sessions agree with each other all along the
    pit exit. Where a pit lane passes the timing line, the laps in and out of it follow complete ones too, so a lap
    that somewhere goes 100 m (`pitStretch`) at under half the pace of its session's best (`pitPace`) is not one
    either. With fewer than two flying laps in all, which say nothing together, the complete laps of one session count:
    the one measured along, unless only another has two. A session whose GPS the Logbook
    rates poor (`gpsCarriesCornerAdvice`) is left out of all this while another is not. With all of them poor the one
    with the best lap is measured along by itself (#963), its laps contradict nothing, and an edge that stands where it
    does only because of them is never sure. `sessions` is the only place that chooses, for the measuring that happens
    by itself, for the sheet and for **Measure Again**.
  - *A file that cannot be read*, on a drive that is not there or not down from iCloud yet. Without the one with the
    best lap nothing is measured by itself, since edges once kept stay, and the next reload tries again; Track Edges…
    says that it cannot be read. Without another the edges are measured from the rest. What was read
    is kept for **Measure Again** only when it was all of it, and only then is a refusal noted.
  - *What tarmac looks like* is learned from the pixels under the laps, along 60 m of track and again along
    12 m, so a resurfaced patch is known for what it is. How far a pixel is from either colour, against how much
    that colour varies, says how like tarmac it is. No colour is assumed.
  - *Where it ends.* Every 0.3 m out to 24 m, an edge is a good one when what is inside it is tarmac and the
    3 m beyond it are not. All the stations of a side are decided together (dynamic programming, 2 for each
    metre between neighbours, round the loop), so a painted line or a patch does not move one alone.
  - *The edge is where the tarmac ends.* A painted kerb is not tarmac, so the edge runs along the inside of it. A
    strip of tarmac at the exit of a corner is, and so is new tarmac across the road, so the edge runs outside them.
  - *What is in doubt.* A stretch is uncertain where the photo shows no clear step; where the road is over 1.6
    times the circuit's usual width; and where it is 3.5 m wider or 3 m narrower than it usually is within 100 m
    either way and gets so by a step, as beside an apron or under a shadow, which has as sharp an edge as the road. It
    is the *width* that is compared, because the lap crosses the road and so draws away from an edge that is
    straight. A step by itself is no reason to doubt: kerbs, strips and the mouths of other roads step the edge of
    any circuit. The side in doubt is the one that is not where it would be if it carried on from either end;
    both only when both are well off.
  - *What the laps contradict.* However clear the photo is, an edge more than 2.5 m inside the space the laps took,
    half a car included, is uncertain and stays so (`lapTolerance`: a wheel on the kerb, the metre by which one
    session's GPS is off the next's, and where the photo lies). The laps went as far as two of them, or one in twenty
    of those that could be laid on the line where that is more, came within 2 m of each other (`lapsAgreeing`), so one
    that left the road moves nothing.
  - *What stands there instead.* The edge carries on across the stretch: the road's width goes evenly from what it
    is before to what it is after, measured from the other edge, and never inside where the laps drove. Where that
    is within 1 m of the photo's own edge the two agree and nothing is left in doubt, nor is it over 12 m or less.
    A doubtful stretch over 300 m is left out, for the estimate, with two exceptions, which are to check. Where the laps
    contradict the photo they say where the edge is not, and it is held outside them however far that goes. And where
    the edge that stands is within 2.5 m of where the laps went along three quarters of the stretch (`leastBorneOut`),
    as beside a long run-off of tarmac, the estimate has nothing better: it goes by those laps alone.
    In a stretch that long the edge also goes by way of any piece of over 12 m where the photo's edge is within 1 m of
    where the laps went: between two lots of other tarmac the road's own edge is doubted for being too narrow. That
    piece stays to check, and what is left on either side of it is a stretch by itself.
  - *No result* rather than a guess: laps that are not on the photo (95 % of them must be), too few pixels to
    learn from, or a photo that itself shows less than 60 % of the edges clearly. Tarmac beside the road does not
    count against the photo: that is for a person to look at.
  - *What the invented photos show* (`EdgeMeasurementTests`, a road whose edges are known): within 0.2 m as a
    rule and 0.7 m at worst, with the laps' GPS 2 m off too. `AwkwardCircuitTests` has a circuit with kerbs, strips
    at the exits, new tarmac, a road that leaves at a shallow angle, a pit lane, a shadow, a width that changes by
    half and laps that cross the road at up to 15 degrees: what is certain there is as near, what is in doubt is
    within 1 m, and under a tenth is in doubt, all of it at the shadow, the pit lane and the other road.
  - *What it cannot tell.* A strip of tarmac beside the road for more than 100 m, not wide enough to pass for a
    second road, is taken for the road; so is an apron less than 3.5 m wide. A shadow less than 3 m over the edge,
    or one that begins beside other tarmac, is taken for the edge.
- **When they are measured.** `EdgeMeasurementPlan.due` names the configurations that have a photo, a timed
  session and no edges, each with its sessions; `LogbookModel.measureNewEdges` goes through them one at a
  time after a reload, when a photo comes and when Track Edges… closes, and saves with no step of Undo. What was
  refused, with the newest session that counted and the photo tried, and what somebody removed is kept in `edge-notes.json` beside
  the photos, so neither is tried again at each launch; nor is one tried without the laps of some session, until its file
  is back or another, or another line or mapping may bring them (#992). Edges that are there are never replaced by themselves.
  What is due is asked again when a measuring ends, and its result is dropped when that is no longer it: edges
  removed or drawn meanwhile, a newer session, another photo. A note that cannot be understood, from a later
  build, is kept in the file as it is and counts as tried, or as removed when even that cannot be told; when the
  whole file cannot be read nothing is measured by itself, and it is not written over.
- **Putting them right.** `TrackEdgeEditor` (ProjectModel) is what Track Edges… edits: a drag moves its place and,
  by a cosine share, those within 24 m; the two edges stay 2 m apart. The file has no estimate in it: a place that
  was only estimated is left out unless somebody moved or confirmed it. The sheet and the
  card count the same thing, the stretches in doubt in the edges as they are or would be kept
  (`CircuitEdgesLine`); a part with no edge is said and not counted, since drawing some of it leaves two. Once
  its sheet has gone an editor changes nothing (`close()`), so a measuring that ends late leaves no step of
  Undo. The sheet shows the circuit's kept photo, one of the open ones of `AerialPhotoSource`, or where there is none a
  satellite picture on the driver's own account, which nothing keeps and whose edges are not handed on
  ([logbook.md](logbook.md), #942). They carry that picture's credit.
- **Kerbs.** From `CornerDetector`'s corners on the reference: the inside edge from entry to
  apex, the outside edge from apex to exit, which is where circuits put them.
- `sample(atDistance:)` interpolates (wrapping) and `nearest(to:)` finds the piece of road a
  point is on — distance round the lap and metres right or left of the line — through a
  20 m cell grid, so lifting a whole lap onto the road costs nothing much.

`ReplayLap` (`ReplayLap.swift`) is a lap as a car on that road: its line in the plane's metres
with up taken from the road where each point is (plus 5 cm), so a line sits on the tarmac
whatever its own altitude says; `position(atElapsed:)` says where the car is so many seconds
after it started, pointing the way it was going, and waits at the line once home.
`ReplayField` is laps started together: `standings(at:)` orders them by distance (the quicker
lap first among those home) with each car's gap to the leader — how long ago the leader was
where this car is now; once both are home, the difference of their lap times — and
`time(toCorner:following:)` is the replay time a jump to a turn lands on, three seconds before
the followed car's apex so the braking shows.

Tested on the synthetic stadium circuit (`TrackModelTests`): the loop closes at the lap's length,
kerbs appear only inside the two bends and on the right side of each phase of a right-hander, a
second line driven 4 m to the north moves the road to have both on it, a noisy 10 m hill comes out smooth and
closed, `nearest` tells right from left, and two laps at 30 and 25 m/s stand 50 m apart after ten
seconds with the gap the leader's speed says. The edges are tested on `RacingLineCircuit`, a 12 m
road of known centre driven as racing lines: on a stadium the edges are within 1.5 m of the true ones at
each bend's entry, apex and exit, and round the lap a sixth as far out as those of a ribbon of equal
width about the same line. So they are on an L of 40 m quarter-turns both ways, with room between
them for each to stand alone. An S of two quarter-turns with 25 to 60 m between, its line held to one side
until the second, is within 2.5 m from apex to apex. One lap alone, laps to one
side of the line, one excursion among three laps or more, two laps wide together, laps spread wider than
12 m, a corner on the finish line, hairpins and a circuit with no corners each have
a test of their own. With the fixture's true edges given (#918), the road is within 0.3 m of them at every
sample, straights, bends and the S alike, whatever the spacing of the edges' points; a road that runs back
beside itself twice, a missing stretch, laps beyond an edge, a line outside one, edges listed against the lap or on the wrong side, and damaged
edges have theirs; and with no edges the road is the same to the last bit.

## The scene (#414)

`Sources/RenderKit/Replay/` has two layers. **Mesh builders with no SceneKit in them**
(`MeshArrays.swift`): `RoadMesh` walks the line and emits each sample's left and right
edge (a pair per sample and a seam pair, so the loop closes), normals tilted by the climb,
texture coordinates along the strip; `KerbMesh` the same strip just outside whichever edge the
model flags, lifted 2 cm, its v coordinate in stripes so a two-pixel red-and-white texture
repeats every 2 m; `LapRibbon` a lap's points as a 25 cm quad strip 5 cm above the road, since
SceneKit on Metal ignores line width. Quads are wound counter-clockwise seen from above —
SceneKit's front face — which `ReplayMeshTests` checks with a cross product, along with vertex
counts, widths, lifts and the coordinate mapping: east is x, up is y, north is −z, so the world
stays right-handed, and a heading clockwise from north becomes a yaw of −θ for a node whose own
forward is −z. **The SceneKit side** (`SceneGeometry.swift`, `TrackScene.swift`) turns the
arrays into `SCNGeometry` through the raw-data sources (no `SCNVector3` copies), and builds the
scene: a 20 km ground plane just under the lowest sample in the sky's fog, the road in lambert
grey, the kerbs, a post and a billboard label at each corner's apex on the outside of the bend,
each lap's ribbon in its palette colour with depth writes off and a higher rendering order (a
5 cm lift alone z-fights at distance), and a car per lap — a wedge of boxes on four cylinders,
flattened into one draw — with its name on a billboard that scales with distance so it reads the
same size near and far. Labels are Core Text drawn into a `CGImage` on a plane; `SCNText` is
slow to make and awkward to centre.

Everything runs on the main actor: `apply(time:dt:)` puts every car where its lap says and then
the camera. The cameras are per-frame updates, not constraints, so the easing is in seconds:
**Chase** sits 14 m behind and 5 m above the watched car, easing with a 0.25 s time constant;
**Trackside** is the nearest of fixed posts every 150 m, 25 m to the left of the road's edge, with a
narrower lens; **Above** is orthographic straight down (a hair to the south of vertical, since
exactly vertical has no up) over the followed car, or over the whole circuit when nobody is
followed; **In Car** sits in the driver's seat looking along the heading; **Free** is an orbit
about the followed car or the circuit's centre at the view's yaw, pitch and distance. The
watched car is the followed lap, else the leader.

A change of camera, or of the lap followed, moves from the old view to the new over 0.6 s
(`ReplayViewChange` in `ReplayView.swift`). What is mixed is the camera's place, its heading (the
short way round), how far along the ground and how far down its target is, and the field of view: the
horizon stays level, the tilt stays between the tilts at the two ends, and nothing can turn over near
the vertical, as it can when a target is mixed and looked at with a fixed up. The orthographic lens of
**Above** only ever looks straight down (#925). On the way there and back the lens is in perspective,
and the end it goes to or comes from is `ReplayView.inPerspective`: the same look from
`scale / tan(fieldOfView / 2)` over the target, where the same height of ground fills the picture, so
the change of lens changes nothing but how lines converge. That can be kilometres up for a whole
circuit, and SceneKit's haze goes by the distance from the camera, so the haze's start and end move with
it, to leave the middle and the sides of the picture as hazy as in the settled view; so does the far
limit of what is drawn, and the cars' names are sized as from the settled height. From one lap to
another or to the whole circuit within Above the lens stays orthographic and its scale moves too.
`set(camera:following:)` changes no lens itself: `apply` changes lens and pose together, so no frame
has one without the other. With `blendsCameraChanges` off the next `apply` is at the new camera at once;
the Replay window turns it off for the system's Reduce Motion, and while it puts a rebuilt scene on
the camera already in use.

`TrackSceneTests` build the scene without a GPU (node names and counts, the road's
sources and primitive count) and drive it: cars move with time and sit on the road's elevation,
each camera ends up where it should; `TrackSceneCameraTests` step through every change of camera to and
from Above. There are no golden images of the 3D view: GPU snapshots
differ across machines, and GitHub's macOS runners may have no Metal device at all.

**The ground** (#918, `AerialGround.swift`, `TerrainMesh.swift`). At a circuit that has an aerial photo
([logbook.md](logbook.md)) the photo lies on a terrain; without one the scene is what it was. The plain
ground is a flat plane at the lowest of the road, and a photo down there would be metres under a road on a
hill and slide against it as the camera moves.
- *Height.* A grid over the photo's extent, 9 m to a cell and at most 256 cells a side. Each point is the
  road's own height weighted by the inverse cube of the distance, so near the road it is the road and
  between two legs it goes from one to the other. Then every point of the road and its kerbs, halfway
  between samples too, brings the triangle under it down to 15 cm below the road where it stands higher, each
  corner by its share. Nothing is raised again, so the road is on top everywhere. On a 15 % hill the ground is
  24 cm under the road on average. Where two legs pass each other within a cell or two at different heights
  the lower one decides, and the upper one stands clear of the ground.
- *The border.* Over a band inside the photo's border, as wide as the road leaves room for and at most 200 m,
  the ground comes down to the plain's level and the picture fades into the plain's colour. A photo with
  less than 40 m of itself round the whole road is another configuration's and is not used.
- *Which way up.* v = 0 is the picture's first row, north, as `SCNPlane` has it.
- *Drawing.* With the photo on, the plain ground is drawn first and writes no depth: the terrain meets it
  at the border and is centimetres above it at the lowest of the road, too near to tell apart by depth.
- *What stands on it.* Another leg 30 m away and 10 m higher makes a bank beside this one, which the plain
  ground does not have. So with the photo on, a trackside camera stands 4 m over the road beside it or over the
  ground at its own place, whichever is higher; a corner's sign is raised in the same way and its post
  reaches down to the ground; and no camera is ever less than a metre above the ground under it.
  `TerrainMesh.height(at:)` reads the triangle that is drawn. With the photo off all of it is as on the plain.

`AerialGround.make` is the slow part and runs off the main actor; `TrackScene.ground` and `showsPhoto` can be
set at any time, so a photo that comes while the window is open is laid under the replay as it runs. A lap
ticked makes a new `TrackScene`, which takes the drawn ground over from the one before (`previous:`) when it
is the same, rather than hand the graphics card up to 64 MB again; the window lets go of the photo when it
closes or its source changes. `TerrainMeshTests` holds the road's clearance, the border, the picture's corners
and the scene's nodes, and `TerrainStandingTests` what stands beside two legs at different heights.

## The window (#415)

`ReplayWindow` (`Sources/OnboardStudioApp/Replay/`), a `Window` scene (⌃⌘R) beside the
document or the logbook, the pattern the Coaching window set. `ReplayModel.shared` holds what
it shows: the source (`showFrontProject(editor:)` — the project's lap input and its other data
files; or `show(entry:)` — a logbook session read in on demand), the groups of laps on offer
(the home session's complete laps, then the logbook's other sessions at the circuit through
`LogbookReferences.sessions`, their laps from the entries until a lap of theirs is chosen and
the file read), the laps chosen (the home session's three quickest to begin with, each in the
next palette colour), and the replay built from them: `rebuild` reads any session a chosen lap
needs, builds the `TrackModel` (from the home session's best lap and all its complete laps, whichever
are chosen, and its circuit's edges, so it is cached by those two), the photo's ground for that road
(cached by the road and the picture) and the `ReplayField` off the main actor, then the `TrackScene` on it; a later choice supersedes an earlier build.

`ReplaySceneHost` wraps an `SCNView` subclass with the keys and gestures a replay wants (Space,
← →, 1–5, drag to orbit, scroll or pinch to zoom) and a display link on the main actor that
advances the clock and tells the scene the time each frame — no render-thread delegate, so no
isolation plumbing, and the exporter can call the same `apply`. The view is labelled for
VoiceOver and everything it shows is also a control: the lap list of toggles, the standings
(a click follows a car), the HUD (speed in the app's unit, lap time, gap), the mini-map (a
`Canvas` of the track's samples with the turns numbered and a dot per car), the transport
(play, the scrubber with its value read as a lap time, the clock), and the toolbar's camera
control, Go to Turn menu and speed menu. The window opens from the Logbook's **Replay…**, the
Coaching window's **Replay** and Window ▸ Replay.

## What comes next

#416 the release; then, as a
milestone of its own, the same scene rendered into the exported video as a display object.
