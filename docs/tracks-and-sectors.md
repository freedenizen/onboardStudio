# Tracks and sectors

Design for circuit identification, the start/finish line, sector timing and what the track map
draws. Written from measurements against a real RaceChrono session at Sonoma and from a licensing
survey, both recorded below so the reasoning can be re-checked rather than taken on trust.

Issues: #64 sectors, #65 circuit identification, #66 start/finish editing, #67 map display,
#68 `.rcz` import, #71 VBO `[laptiming]`.

## The constraint that shapes everything

**No open data source can supply sector definitions.** Checked:

| Source | Licence | Gives |
| --- | --- | --- |
| Wikidata | CC0 | Circuit name, one coordinate, country. No geometry. |
| OpenStreetMap | ODbL | `highway=raceway` geometry; *sometimes* a `raceway=start-finish` node. **No sector tag exists** — only an unfinished relation proposal. |
| `lovely-track-data` (via track-atlas) | CC **BY-NC-SA** | Real sector geometry — but NonCommercial, so unusable in a public MIT repo regardless of whether Onboard Studio is ever sold. |
| RaceChrono / VBOX / TrackAddict / AiM | Closed | No published API or licensing route found for any of them. |

Nor does the logger have them. A `.rcz` archive was unpacked: `session.json` carries `trackName`,
`trackId`, `bestLaptime`, `optimalLaptime` and per-lap timestamps with an `isInvalid` flag — and
**no sector or start/finish geometry**, even though RaceChrono plainly computes an optimal lap
internally.

So sectors are derived or drawn. There is nothing to fetch.

## Circuit identification: Wikidata, not OpenStreetMap

**Wikidata**, queried for `wdt:P31/wdt:P279* wd:Q2338524` (motorsport racing track), returns
**1,330 circuits in 133 KB of CSV** with name, coordinate and country, under **CC0** — no
attribution obligation, no share-alike, no dual-licensing. Matching the reference session's
centroid against it:

```
session centroid 38.16237, -122.45739
   0.27 km  Sonoma Raceway
  91.52 km  Altamont Raceway Park
```

A 340× margin to the runner-up. Nearest-centroid identification is unambiguous and the list is
small enough to bundle without thought.

### What was built

`Sources/TelemetryKit/CircuitCatalog.swift`, with the list at
`Sources/TelemetryKit/Resources/circuits.csv` — **1,290 circuits in 67 KB**, refreshed by
`Scripts/update-circuits.sh` (which holds the SPARQL query, so the file has provenance rather
than being a mystery blob). Nothing queries the network at run time; the list ships with the app.

Three things the data forced:

- **Ask for labels in one language and ~130 circuits arrive as `Q12345`.** The query falls back
  through nineteen languages, which leaves twelve with no usable name at all; those are dropped.
- **Names are not identities.** Wikidata lists *three* Brazilian circuits called "Autódromo
  Internacional Ayrton Senna", and nine other names are duplicated. The Wikidata id is what a
  saved reference stores, and the refresh script sorts by name *then id* or the file is not
  reproducible between runs.
- **Some venues share a coordinate exactly.** The Isle of Man's Clypse, Four Inch and Highroads
  courses sit on one point. A nearest-point match between those is a coin toss, so `Match` carries
  the runner-up distance and an `isConfident` flag: confident when the file's own track name
  agrees, or when the runner-up is at least ten times further away. Sonoma passes on both counts;
  the Isle of Man passes on neither, and the app should ask rather than assert.

The file's track name only ever *confirms* a coordinate — except that a named candidate inside the
radius beats a nearer unnamed one, which is how a venue listed once per layout resolves to the
layout the driver says they drove.

### Remembering a circuit

`TrackDefinition` (ProjectModel) is what was worked out about a venue once: its start/finish line,
its sector settings, a name and a coordinate. `TrackLibrary` keeps them in
`~/Library/Application Support/OnboardStudio/Tracks`, **one `.onboardtrack` JSON file each** —
deliberately separate files rather than a database, because a definition is meant to be handed to
another driver and a file you can attach to a message is the whole point.

A definition is filed under its Wikidata id where there is one, and under a slug of its name where
there is not (a club circuit, a car park, an airfield). The id is preferred because circuits get
renamed by sponsors — Laguna Seca twice — and a definition should outlive that.

A circuit's aerial photo (#918) is not in its definition: it is a picture of several megabytes that anybody
can fetch again, and one photo serves every configuration. `AerialPhotoStore` keeps it beside the
definitions, in `OnboardStudio/Aerial` ([logbook.md](logbook.md)). It comes from the public mapping agency
of the circuit's country (`AerialPhotoSource`, #942), whose credit its record and any edges measured on it name.

**`sectorsChosen`** (#934) is `true` where the driver chose three equal parts. `sectors` says the same three of
a circuit nobody has chosen any for, and there a file's own gates count (`TrackDefinition.hasChosenSectors`,
[logbook.md](logbook.md)). It is written for nothing else: any other `sectors` were chosen, and a definition of an
earlier build reads as not saying, though three equal parts may have been chosen with it. An earlier build ignores the
key and drops it when it saves the definition. A file imported over a circuit chooses three equal parts only where it
has the key; without it the circuit is left with none chosen.

**When it is applied, and when it is emphatically not.** A data file added to a video has its session's
setup from the Logbook (#934, `EditorModel.setUpLaps`). Where nothing times that session, or the file is
none, `EditorModel.applyPendingTrackDefinition`
runs after a compile, and only for a data file the user has just *added*: it names the circuit and,
if that circuit has a saved definition, fills in the start/finish line and sectors. Opening a saved
project does none of this and never will. A definition saved last week must not change how a
project made last month renders — a project-wide rule, and the reason
`DataInputSettings.circuitID` is left as it was found rather than recomputed on open.

**A file with laps of its own takes its session's when the driver asks** (#934). `Project.canTakeLaps` says whether that is
offered: the file does not follow, it is the one of the session it is linked to by its bytes, the Logbook says what times
that session, and what is kept for its circuit can be read. `LapsTaking.read` loads the project both ways and gives the
project as it would be (`Project.useLogbookLaps`), with the laps it names carried over, and a `LapsQuestion` of what the
two readings differ in. That is found by comparing the readings, not the settings, as a flag of an earlier build changes
laps and corners with the same line. `LapsReadBothWays`, in the tests, finds the differences again without that code, and
`LapsQuestionReadingTests` fails on one the question has no line for, and on a line that nothing differs in. A new thing
that a follower takes from the Logbook needs its line in `LapsQuestion`, its topic there, and a case that reaches it.

**A definition also remembers the plan** (#330): `TrackDefinition.plan` is the next-session plan
the Coaching window last made at that circuit, written whenever the plan in a project changes and
the circuit is recognised (`EditorModel.rememberPlan`), and read — never applied — when a project
at the same circuit opens the Coaching window, as "Last time at Sonoma you planned to try…". It
stays behind when a definition is exported, being the driver's own; one in a file that is imported is
taken when the driver has none there (#923). The walkthrough's **Save Plan** keeps a
plan for the circuit from the Logbook too, with no project (#458, `TrackLibrary.remember`): a
circuit planned for the first time that way gets a definition holding the plan and nothing else.
A definition with no start/finish, sectors or corner names (`TrackDefinition.hasGeometry` false —
also what a file that brings its own laps leaves when its plan is remembered) is passed over when
new data is set up, so the start/finish is still suggested from the trace, as with no definition.

**A definition can carry the track's real edges** (#918): `TrackDefinition.edges`, a `TrackEdges` of
the left and right edge of the tarmac as places in the world, in driving order, with where they came
from. They belong to a configuration, as turn names do: each configuration's file has its own, and
one never lends them to another. Replay draws its road at them ([replay.md](replay.md)), and
Coaching draws the edges behind the lines through a corner ([coaching.md](coaching.md)). A project's Track Map
draws a road between them (`TrackRoad`), from the copy in its data input (below). The app measures
them from the circuit's aerial photo, **Track Edges…** on the circuit's card puts them right, and a file may
bring them. Undo of either edit restores what it changed alone: **Name Turns** the turns
(`TrackLibrary.restoreTurns`), **Edit Track Edges** the edges. The start/finish line and the sectors are
set and put back by themselves too (`setTiming`, `restoreTiming`, #934).
Edges alone do not count as geometry (`hasGeometry`), since they say nothing of where a lap starts. A circuit's line, sectors and
turns are changed by a `CircuitChange`, from its card and from a video alike (#934): `CircuitRetimer` writes it, times and
splits the sessions there again, and puts it on the Logbook's Undo. A change writes only the parts it has, so the circuit
keeps the rest. `CircuitChange.saving` makes one of what a video's file has, and never has edges, a plan or a credit in
it: a project knows nothing of the last two, and its edges are only a copy (#923). `CircuitChange.importing` makes one of
an exported file: it has the file's edges when there are sound ones, else the driver's stay; the file's credit is
joined to the one there; the plan always stays. A definition file that is there and cannot be read is not written
over. `forSharing` puts the edges in an exported file; and `setEdges` sets or clears them alone, and at a circuit the app ships a definition of it
writes the edges and nothing else ([below](#definitions-that-ship-with-the-app-584)).

**A project has its own copy** (#918): `DataInputSettings.trackEdges`, taken when a file is bound to its circuit
(`takeEdges(of:)`), as the turns are, so a video renders the same without this Mac's track library. When the
library's differ (`edgesDiffer(from:)`: other places, or other stretches that are uncertain; a new date or
source alone is no difference) the inspector offers them (`CircuitEdgesOffer`), and nothing takes them unasked. A file
that has its laps from its session in the Logbook (`followsLogbookLaps`, #934) is the exception: it takes them with
the laps, and is offered nothing.
An import takes the file's edges when it has some and leaves the project's otherwise (`takeImported`), and
choosing the circuit a file is already at changes none (`setCircuit`); a move to another circuit or
configuration takes that one's.

`TrackRoad` lays the copy along the reference lap and holds only the stretches where both sides are real, with
gaps of up to 20 m between them joined. It never uses Replay's estimate, nor the width Replay gives a road so
that every lap fits on it. A trace keeps its line where it leaves the road (`departures(of:)`): anywhere no road
is known or the car went more than 10 m beyond an edge, and where it stayed more than 3 m beyond for over 100 m,
which is a pit lane behind a wall and not a car that ran wide. A file timed in runs has no road (`roadEdges`).

The inspector shows the match with its distance and its runner-up, says so when the match is not
confident, and offers *Not This Circuit* and a search box. Nothing is insisted on.

`onboard probe` prints the match:

```
Track:     Sonoma
Circuit:   Sonoma Raceway (US) [Q112563]  (0.27 km from the session centre, next 92 km, name agrees)
```

**OpenStreetMap geometry was evaluated and rejected.** Sonoma Raceway is **21 fragmented ways**,
mostly unnamed, only one closed, mixing the dragstrip, pit road and alternate layouts
("Sonoma Raceway 2020", "PWC lower hairpin"). Assembling an outline would mean stitching fragments
and guessing which configuration was driven. The public Overpass instance also timed out repeatedly
during evaluation, and two mirrors disagreed on counts. It would cost the full ODbL compliance split
— an ODbL-licensed data file shipped separately from the MIT code, attribution wherever it appears,
and an unresolved question about whether caching tips a client into holding a Derivative Database —
for a worse result than the driver's own laps already give.

**The file often already knows.** `SessionInfo.trackName` is parsed from the RaceChrono CSV preamble
(`Track name,"Sonoma"`) and from GPX, but today it is used only by `onboard probe` — the app
discards it. Use it directly, and let the coordinate match confirm or correct it.

## The outline comes from the driver's own laps

Already true, and measured to be good. On the reference session: 108k points over nine laps, but
lap-to-lap spread is **0.9 m median** on a ~4 km lap (90th percentile 2.2 m), and the session
bounding box is **96% circuit**. At overlay size the nine-lap overdraw is under a pixel and the
framing is already right.

**The outline does not need fixing.** #67 is display options, not repair.

### What was built

Four options on `TrackMapParams`, each independently switchable and **all off by default**, so a
project saved before them draws the outline it always drew:

- **`colorBySector`** paints each sector of the trace its own colour. The outline is stroked once
  per run of same-sector points rather than once per point, and consecutive runs overlap by a
  point so the colours meet instead of leaving a gap.
- **`showSectorTicks`** draws a line across the track at each boundary, square to the direction of
  travel there, numbered. There is no `S1` tick: the first sector begins at the start/finish line,
  which is not a sector boundary. The number goes on the side of the tick facing the middle of the
  map — the map is framed to the trace, so a label on the outside falls off the object, while the
  middle of a circuit is the one place reliably empty.
- **`trace = .referenceLap`** draws only the lap sectors and deltas are measured against, and
  frames the map to that lap. It is much crisper, and it leaves the pit lane and the paddock out
  for free, because the reference lap never went there.
- **`trace = .trackOnly`** is the default for a new map, and is #95. See below.
- **`showCornerNumbers`** numbers the corners from the reference lap's curvature.

### Finding the track in the trace (#95)

A session is not only laps. The car leaves the pits, comes back in, is driven to the paddock and
parked, and every metre of it is in the file. On a map that is worse than clutter, because the map
is framed to fit the whole trace: **one trip across the paddock shrinks the circuit into a corner
of the object.** On the reference session the paddock run makes the drawn map about half the size
the circuit alone would be.

`.referenceLap` already avoided this, but it draws one lap and needs laps to have been detected.
`TelemetryKit/TrackExtent.swift` answers the question directly and needs no laps at all: **a
circuit is what gets driven over again and again, and a pit lane is not.** Each sample is asked how
many separate times the car came within 12 m of it, and the ones with far fewer visits than the
busy parts of the trace are not the track.

Four decisions in it are worth not re-deriving:

- **Visits are counted as unbroken runs of samples, not by a time gap.** A time threshold has to
  sit below the lap time and above the time spent crossing a 12 m circle, and no single value does
  both for a Nordschleife lap and a kart lap. Pick 20 s and a 20 s kart lap folds every lap into
  one visit, the answer collapses and nothing is excluded. After thinning, index distance *is*
  ground distance, so a run of consecutive samples is one pass with no constant to tune.
- **The threshold is `max(3, typical / 2)`, and the floor of 3 does the work.** A pit lane is
  driven **twice** however many laps follow it — out at the start, in at the end — so a purely
  proportional threshold lets it through on anything under six laps.
- **Answered on a trace thinned to one sample per 4 m.** The reference file records at about
  93 Hz, which asks the same question ten times per car length: 131,526 samples took **109 s**
  unthinned and **0.35 s** thinned, for the same answer. It is memoised on top, because a plan is
  built per timeline cut and the editor builds its own.
- **Stretches under 4 s are made to agree with what surrounds them.** Without it the pit exit
  merging alongside the track puts a half-second of "circuit" inside the out lap, and the out lap
  rejoining puts a three-second hole just after the start/finish line. Both drew as visible faults.

When too little was repeated to tell — a hillclimb, a single flying lap, a two-lap session where
the pit lane was also driven twice — **the answer is rejected and the whole trace is drawn.**
Drawing almost none of a session is a worse answer than drawing all of it.

On the reference session this leaves exactly **two** stretches out: everything before the first
complete lap, and everything after the last. Every complete lap survives whole. A lap with a hole
in it would draw as a broken circuit and is the real failure to guard against, so the tests assert
it directly.

**What it does not claim to solve:** a pit lane running *alongside* the pit straight, within the
12 m radius, is not distinguishable from the track by this or by any other means available here.
The last few metres of a pit road survive where it meets the circuit, and should.

Because the outline now has gaps in it, `TrackProjection` carries `segments` and the renderer
strokes each separately — joining two would rule a line straight across the circuit from where the
car left it to where it came back. The car's dot is also held inside the object: it is not part of
the cached trace image, so a car in the pit lane would otherwise draw loose over the video.

### Corner numbering is the circuit's, and it is not sequential

Numbering detected corners 1…N is wrong at most venues. **Sonoma runs 1, 2, 3, 3a, 4, 4a, …** and
letter suffixes are normal — Watkins Glen, Road America and most club circuits have at least one.
So a corner label is a **string**, and the count of official turns is not the count of corners a
curvature detector finds.

**Nothing publishes it.** Checked, not assumed:

| Source | Licence | Corner data |
|---|---|---|
| Wikidata | CC0 | **None.** `P361` / `P131` / `P527` against Sonoma, Suzuka, Silverstone, Laguna Seca, Road America and Watkins Glen returns 27 items — all circuit *layouts* ("Silverstone 1991 Grand Prix layout") and facilities ("Suzuka Circuit Onsen"). Not one corner, no coordinates. |
| OpenStreetMap | ODbL | **Effectively none.** Overpass over Sonoma returns 13 named elements: `Dragstrip`, `Pit Road`, `Sonoma Raceway`, `Sonoma Raceway 2020`, a karting centre and one informally-named way, `PWC lower hairpin`. No turn numbers — and ODbL is rejected here anyway. The public Overpass endpoint refused the request and a mirror was needed, the same fragility the earlier evaluation found. |

So corner numbering lands where sector geometry landed: **derived or drawn, never fetched.**

`TrackDefinition` remembers them per circuit — which is the point of a shareable definition, since
one driver working out that Sonoma goes 3, 3a, 4, 4a saves everyone else doing it.

**Names attach to the corners the detector found**, which are the ones numbered on the map. That
sidesteps the count mismatch: the driver assigns `3a` to whichever corner it is, rather than the
app trying to reconcile twelve detected corners with fourteen official turns.

Until names are set the map shows `1…N`, and the inspector says in as many words that this is a
count and not what the circuit calls them.

### A name is pinned to where its turn is (#548)

Names were first kept as a list in driving order — `cornerLabels: ["1", "2", "3", "3a"]` — and
given to the corners found by their place in it. **The detector does not find the same corners on
every lap.** A short kink near the line is above the curvature threshold on one lap and below it on
the next; on a real session some laps found one corner more than the rest. On those laps every
name after the extra corner moved one turn along — and Trends, which lines corners up across
sessions *by name*, compared one session's 4 with another's 3a.

So a name is now a `TurnName`: the label, the **apex's latitude and longitude**, and the **bend
on the ground** from entry to exit, a point every 10 m. `CornerDetector` gives every corner it finds
its apex and its bend, and `CornerNaming` gives each pinned name to a corner within **40 m** — the
lap's apex to the named bend, or the named apex to the lap's bend, whichever is nearer — closest
pairs first, each name and each corner once. A position names the same piece of tarmac on any lap, from any start/finish line, in
any session and in a definition from another driver; a distance into the lap does none of that.

- **A corner the lap found that no name reaches** is called by the named turns either side,
  `3a–4`, going round the line (`4–1` before the first). That is the same on every lap that finds
  it, so Trends can still line it up, and Coaching still has something to call it. The **map does
  not number it**: it is not one of the circuit's turns.
- **A pinned name the lap did not reach** is simply unused on that lap and kept.
- **The first name the driver types pins every corner** of the lap with the name it shows at that
  moment — the old list's name or its count — so naming one turn does not leave the rest called by
  their neighbours. A blank field unpins that turn.
- **Projects and definitions saved before** have no pinned names, and `CornerNaming` reads their
  list exactly as before, by position: they render as they did. The list is emptied the first time
  a name is pinned in that project.

**Why the bend and not only the apex.** Matching apex to apex was tried first and failed on a
real session: the apex of a long constant-radius bend wandered along it by about twice the radius
from lap to lap, so two long turns lost their names on most laps. Against the whole bend, every
turn kept one name on every lap, whichever lap it was named on. The same session showed the
opposite trap: a kink at the entry of a long turn lies on that turn's bend as much as the turn
does, so between two corners on one bend the one whose apex is nearer the named apex is matched
first (a quarter of the apex distance is added to the score).

### Naming the turns from the circuit's card (#550)

Names belong to a circuit, and most of what reads them is in the Logbook, so they are named there:
**Name Turns…** on the circuit's card opens a sheet that draws the circuit from the personal best
session's best lap — the same lap `LogbookEntry.cornerRecords` reads corners from — with a field per
corner. `CornerNaming.naming` pins every field's name to that lap's bends at once and keeps names
pinned to turns that lap did not find; `CornerNaming.numbering` is the "4, 5, 6… after a 3a" help.
Saving writes the circuit's (or configuration's) track definition as one step of the Logbook's
Undo, and the sessions there read their corners again with the names (`LogbookReferences.load`
with the library), which is what Trends, goals and plans read.

The sheet is also **Session ▸ Name Turns…** (#819), for the circuit whose card is showing, else
the circuit of the session on show (`LogbookWindow.nameTurnsOnShow`); both build the same
`TurnNamingRequest`. The card says what the circuit's turns are (`CircuitTurnsLine`): how many the
best session's best lap finds (its `LogbookEntry.corners`, when read by this build's measurement),
how many names the definition pins, or the hand-set count when `turnsSetByHand`. It reads the
definition the Logbook keeps (`LogbookModel.trackDefinitions`), which saving and its Undo reload, so
it changes with Done and back with Undo.

A click adds a turn where the line drawn between the lap's points passes within 10 points of it
(`LineReach`); it was measured to the points themselves, 5 m apart, which stand further apart than
that once the map is zoomed in. A dashed ring shows where a click would add one before it is made.

On a project's track map each corner's number is written beside the line, not on the apex
(`CornerLabelPlacement`, #819): tried every 15° round from the outside of the bend (away from the
chord between points either side of the apex), each direction moved out until the number's ink
clears the stroked line, and the nearest place taken with a small cost for each step towards the
inside — inside the map, clear of the line, and clear of the numbers placed before it and the
sector ticks' numbers. With no such place it goes where it clears the other numbers, then where it
overlaps them least; a number is never left off. A map saved before keeps them on the apex
(`TrackMapParams.legacyCornerLabelsOnApex`). Since #862 a number must stand by its own bend: one
that this placement, in turn order, put nearer another stretch of the line than its own bend is
placed again, the astray numbers first, by their bends (farther out, then overlapping least, never
across another stretch). A map saved before keeps the turn-order places
(`TrackMapParams.legacyCornerLabelsInTurnOrder`).

### Getting turn names right before the driver types them (#551)

Every circuit starts out counted 1…N, which is wrong at most of them. What could give the app
accurate names ahead of time, checked on 2026-11-13:

| Route | What it would give | Verdict |
|---|---|---|
| **Pinned names** (#548, done) | Names that stay on their turns across laps, sessions and drivers | The precondition for every route below: a bundled or shared name is worthless if it slides |
| **A bundled library of contributed definitions** (#584, done) | Turn names, start/finish and sectors for the circuits contributors have driven, shipped with the app | The contributor's own laps place the turns, the circuit's published map gives the numbering, and a numbering is a fact, not a work — so a definition can be dedicated CC0 by the person who made it. Shipped with LapViz's European start/finish and sector lines (MIT) to begin with; see "Definitions that ship with the app" below |
| **LapViz `circuits.json`** (found 2026-11-14) | Start/finish and sector gates, two end points each, for 196 layouts: European, many of them kart tracks, no US circuit but MSR Houston; **no turns** | **Used** (#584), under MIT with Mengal SRL's notice. Its owner says the lines came from satellite imagery or recorded sessions; not verified against laps |
| **OpenStreetMap corner names** (and what is built on them: raceline, kruslim's visualiser) | Named corner points at some venues — Spa fully, most others few or none — names but no turn numbers | **Not used**: ODbL share-alike, so a bundled folder of them would have to stay ODbL; the user chose not to (2026-11-14) |
| **apex-tracks, PitLogger/tracks** | The right fields under MIT or CC0: start/finish with heading and width, sectors, numbered corners | Empty when checked (2026-11-14); worth watching, and a natural home for the CC0 definitions contributed here |
| **Agreement across laps** (#585, done) | A corner list that does not change from lap to lap: keep the corners found on most laps of the session, drop a kink found on one | Removes most `3a–4` labels before anyone sees them. It changes which corners a project's map numbers, so it applies to projects created after it (schema 5) |
| **Numbering help in the naming sheet** | Typing `3a` on a corner offers to call the ones after it 4, 4a… or 4, 5… | Cheap, and it is the step a driver repeats at every new circuit |
| **A circuit's official list typed in** (turn labels only, no positions) | `1, 2, 3, 3a, 4, …` per configuration, offered in order as the driver names corners | Half a route: still needs positions, so it only shortens the typing. Facts from a circuit's own map may be typed in; copying the map or a site's text may not |
| **Wikidata** | Circuit name and position | **No turns.** No property for a turn count or for turns exists, and its 213 layout items cover about fifteen F1 circuits' historical layouts, without geometry |
| **OpenStreetMap** | Track geometry, an occasional named bend | **Rejected.** ODbL share-alike, no turn numbers at the circuits checked |
| **`lovely-track-data` / track-atlas** | Sectors and some corners | **Rejected.** CC BY-NC-SA, unusable in an MIT repository |
| **RaceChrono, VBOX, AiM, Garmin Catalyst, Harry's LapTimer** | Their own track databases (Catalyst names corners) | **Rejected.** Closed; no published API or licensing route |
| **Tracing satellite imagery or a circuit map image** | Apex positions | **Rejected.** Apple's and Google's map terms forbid deriving data from their imagery, and a circuit's map drawing is copyrighted even though its numbering is not |
| **Scraping Wikipedia turn lists** | Labels for well-known circuits | **Rejected** as a bulk source: CC BY-SA text, inconsistent, F1-centred, and still no positions |

So the ranked plan is: pinned names (#548), naming from the circuit card with numbering help
(#550), configurations so each layout keeps its own (#549), then the bundled contributed library
and agreement across laps. Nothing here fetches anything at run time.

### Corners the laps agree on (#585)

Everything that numbers corners — the track map, corner-aware sectors, Coaching, Trends, the
naming sheet, `onboard probe --corners` — reads them off one reference lap, the best one usually.
The detector reads each lap on its own, and the laps of a session do not all find the same
corners: a slight kink after the line, or a lift near the end of the lap, is a corner on some laps
and not on others. When the reference lap was one of those, the kink was a corner everywhere, the
counts after it were one more than on the other laps, and a named circuit showed it as *3a–4*.

So a corner of the reference lap is kept only when **more than half** of the session's complete
laps find a corner on the same bend (`CornerAgreement`, `TelemetrySession.agreedCorners(of:)`).
"The same bend" is the test pinned names use (#548): within 40 m of the bend, and **one to one,
closest pairs first** for each lap. One to one matters: on a real session the kink sat a few
metres before a real turn, within reach of that turn's bend, and while any corner within reach
counted, every lap that had only the turn "found" the kink too and it was never dropped.

- **At least three laps vote.** With two, a kink on one is as much the circuit as its absence on
  the other, and every corner is kept. Laps without a position do not vote.
- **The reference votes for its own corners** when it is one of the session's laps; a rolling lap
  or a lap spliced from several is only voted on. A reference from another session is read as it
  is: its own laps are not there to vote.
- **A corner most laps find is added when the reference missed it** (#598). The best lap is the
  likeliest to straighten a gentle bend, so it was the lap most likely to be a corner short. The
  other laps' corners that pair with none of the reference's are grouped bend by bend the same
  way, one to one, and a group found on more than half the laps is placed on the reference lap
  where it drove that bend: entry, apex and exit are the reference path's nearest points to the
  group's most central corner, looked for only around the apex so a parallel straight cannot take
  them, and the corner keeps that lap's turn. It is not added where the reference lap passes no
  nearer than 40 m, nor inside a corner the reference already has — two bends it drove as one stay
  one.

It changes which corners a project numbers, so it applies to projects created after it: a project
saved before schema 5 keeps every corner its reference lap finds (`legacyCornersPerLap`), and one
saved at schema 5, between #585 and #598, keeps corners only being taken away
(`legacyCornersOnlyDropped`; `docs/project-format.md`). The Logbook's corner readings step to
measurement 4, so Trends offers to read the corners of sessions entered before it again. Replay's kerbs are left as they were:
they are drawn where the lap turns, and a real kink there is a real kink.

### Definitions that ship with the app (#584)

`TrackLibrary` reads two folders: the driver's own, and behind it a read-only one bundled with the
app (`Sources/ProjectModel/Resources/Tracks`, `TrackLibrary.bundled`). For any circuit and
configuration **the driver's own always wins**, and everything that writes, writes the driver's folder. What
it writes there is one of two things:

- **A copy**, when the driver sets the circuit up: a turn name, *Save Start/Finish, Sectors and Corner
  Names*, an import. It starts from the shipped definition and does not follow later versions of it: the
  driver's settings are the driver's. *Use the Built-In Line and Sectors*, on the circuit's card and in a video
  whose file has laps of its own, puts the shipped line and sectors in it again; turns, edges and the plan stay.
- **An overlay**, when only a plan or the track's edges are kept (#918), which the app does by itself. The file
  has the plan, the edges and no geometry (`hasGeometry` false), and `TrackLibrary` lays them on the shipped
  definition whenever it reads: `definition(id:)`, `all()` and an exported file have both, `source(of:)` still
  says `.builtIn`, and a later version of the shipped file comes through under them. An overlay with nothing left
  in it is removed; naming a turn makes the full copy, plan and edges kept; undoing that makes it an
  overlay again. Edges the shipped file itself has can only be taken away in a copy, since an overlay cannot
  say "none".

Under UI tests the app reads no shipped
folder, so what ships cannot change what a test finds at a fixture's circuit; a plain
`TrackLibrary(directory:)` reads none either, for the same reason in unit tests.

A shipped definition is used where a driver's saved one already was, and nowhere else: a data file *added* at
the circuit starts with its start/finish and sectors, a Logbook import takes its sectors, and its line when
the file has neither laps nor a start gate of its own (below), its turn names name the corners, and its
configurations are offered in the Configuration menu. **Opening a saved project applies nothing**, as before,
so no project changes how it renders.

**What ships today** is LapViz's start/finish and sector gates (MIT, © Mengal SRL; its licence
ships beside them as `LICENSE-LapViz.md`) for the layouts at circuits the catalogue knows, written
by `Scripts/import-lapviz-tracks.py`, each with `credit` "LapViz (Mengal SRL), MIT":

- **A gate becomes a line with no heading**: its midpoint, and half its length as the half-width
  (at least 12 m). A line with no heading lies across the track wherever the lap crosses it
  (`FinishLine`), so the direction of travel, which LapViz does not give, is never guessed — and
  one line serves a circuit driven either way.
- **Matching a layout to a catalogue circuit**, best first: a circuit within 3 km sharing a word of
  the layout's name; else one within 400 m whatever the catalogue calls it (the catalogue knows
  Donington by a Japanese label and Brno as the Masaryk Circuit); else one within 3 km sharing a
  word of its town. Distance alone never beats a name — the catalogue has an entry a few metres
  from Tor Poznań under another name. A kart track matches only a catalogue venue that is a kart
  track itself, so a kart circuit beside a car circuit never hands the car circuit its line.
- **Configurations**: a circuit's only LapViz layout is its usual one (a bracket on a lone layout
  names a place more often than a layout: "(Imola)", "(Le Mans)"). At a circuit with several, the
  bracket is the configuration — Silverstone's Grand Prix, International and National — and so are
  an unbracketed name's own words beyond the circuit's, Nürburgring's Nordschleife. Where every
  layout is bracketed there is no usual one, so nothing is filled in until the driver says which
  configuration a file drove; choosing it in the Configuration field brings its lines in.
- **No turn names.** LapViz has none, and the only positioned names published anywhere are ODbL.
  Turns are still named by drivers, and contributed.

### Contributing a circuit (#584)

A contributed definition is a `.onboardtrack` file the contributor dedicates to the public domain
under CC0, so the app can ship it and anyone can reuse it. Only what you can dedicate goes in:

1. **Drive it and set it up in the app**: place the start/finish on your own laps, set the sectors,
   and name the turns on the circuit's card (*Name Turns…*) with the circuit's own numbering — a
   fact, readable from its published map. Never trace the start/finish, sectors or turns from any
   imagery or a circuit's map drawing, and never copy a map's or a site's text.
   The **track's edges** (#918) are the one thing that may come from a picture, and only from an open one:
   edges the app measured from the aerial photo it fetched, put right over that photo in *Track Edges…*,
   are fine, whether the photo is in the public domain, as the USGS's NAIP is, or under a licence that asks
   for a credit, as most other countries' are (#942). Nothing may be traced from, or adjusted over, imagery
   whose terms forbid deriving data from it: Apple, Google, Bing and Esri among them. Nor may edges measured on or put
   right over a satellite picture from Mapbox or MapTiler be contributed: those are for the driver who measured them
   alone (#942). *Export Track Definition…* leaves them out, and `TrackLibraryBundleTests` refuses a file that has them. The file's
   `edges.source` has to say which photo, as the app writes it (`"kind": "aerialPhoto", "detail": "USGS NAIP,
   2022"`, or `"detail": "PNOA CC-BY 4.0 scne.es"`). **Leave that credit in the file**: it is what the licence
   asks for, and it stays with the edges, which CC0 does not cover where the photo's licence wants a credit.
2. **Export it** from the circuit's card in the Logbook (the More menu, *Export Track Definition…*) or from the editor's Track section.
3. **Open a pull request** adding it to `Sources/ProjectModel/Resources/Tracks`, named by its id as
   the app names it, with a row in that folder's README saying who made it and how, and a line in
   the pull request dedicating it to CC0. `TrackLibraryBundleTests` checks that it reads, is filed
   under its own id, is at a circuit the catalogue knows, says something about the circuit, carries
   no plan and no edges from Mapbox or MapTiler, and is in the README.

A contributed definition of a layout LapViz also covers replaces LapViz's file, and the importer
does not write that layout again while it is there.

### A session's line, set in the Logbook (#934)

**Start/Finish and Sectors…** (`StartFinishSheet`) says what times one session: its file, its circuit's line or
a line of its own (`SessionTiming`, `docs/logbook.md`). What is edited is `StartFinishEditor` (ProjectModel), a
model with the sheet's own Undo; the map (`StartFinishMap`) draws and drags the line with the video editor's
`TrackMapEditing`. The laps said while the line moves are worked out from the file already read
(`TimingPreview`): crossings by `LapDetector`, short laps demoted, the laps left out not counted, which is what
reading the file with that line does, and a test holds the two to each other. Done reads the file again
(`LogbookReferences.retime`), as nothing else says what every figure of the new laps is.

The choice says whose line is on the map. With the circuit's chosen, a line placed or moved is the circuit's
(`StartFinishEditor.circuitMove`), and Done moves it for all its sessions; else the track library is not written.
Whose a first line is, placed while the file's laps or nothing time the session, is said in one place
(`StartFinishEditor.choiceOfFirstLine`): the circuit's where no line times the sessions of that configuration, neither
its own nor the usual layout's that it goes by, else the session's. A line that gives no whole lap where the session had some is refused, in the sheet and by `retime`.

**Opening the sheet changes nothing.** It opens on the line that timed the session, also where the circuit's, or
its configuration's, is another by now (`StartFinishEditor.otherLine`): taking that one is a choice. Moving the one on
the map moves the circuit's from where it is now, so the sheet says before that how far away that is
(`whereLineIsNow`). The circuit's card opens the sheet on a session the circuit's line times, else on one nothing
times, with the circuit's line chosen for that one alone (`CircuitTimingSession`).

**Moving the circuit's line** is `CircuitRetimer` (MediaKit): the session of the sheet is timed first, and if that
fails nothing is changed; then the line is written (`TrackLibrary.setTiming`), and the other sessions are read one at a
time in the background. Sessions that go by the line wait while it is being moved, whatever step they are to be read
for, and only once it is moved do they leave that step for this one.

- Which sessions: those timed by the circuit's line whose line is another after the move (`CircuitRetiming`). That is asked
  of each session, as a configuration with no line of its own goes by the usual layout's. One of an earlier build is
  noted before the line goes, or its laps would not be found again.
- How many first crossings are left out is each session's own. The library keeps the count it had.
- It is one step of Undo, registered before the others are read, which gathers what each was (`RetimedSessions`). Undo
  half-way drops the rest, and a reading that lands after it is put back. What the driver wrote since stays, and so
  does a line placed since.
- The sessions and the definitions go back together or not at all (`CircuitRetimer.write`, `TrackLibrary.whole`): where
  one cannot be written, what was is put back, and the bar says so with **Try Again**. The step keeps its place in the
  Edit menu, so nothing hangs on the bar. Redo of a line over one placed since does nothing, and says so.
- The bar says what could not be written over everything else, then what is being read, then what came of what was read:
  only of a step with something to say, and of one that was over while another was read, when that one is.
- Numbered turns with a goal or the plan on them are pinned as names to their bends in the same step, where the line would
  have some of them counted another way (`TurnPins`). So are those of each configuration that goes by the line, from one
  of its own sessions (`CircuitRetimer.pins`); where none of them can be read, its turns are counted from the new line.
- A session timed by the line as it was, or split into other sectors than the circuit has now, is told by its note
  (`TimingsBehind`) and offered to be read again, never unasked. Reading the sectors again leaves the laps alone.
- So is a session with no laps, unless the line there is now was tried on it and gave it none. That is noted on the entry
  as the line that was tried (`circuitLineTried`), by an import and by the retimer, where the file gave a position to try
  it on. One of an earlier build has no such note, though its import tried the usual layout's line as the library had it
  then: the one that came with the app, or the driver's own. So with no note the line that came with the app is not
  offered, and any other is, until it has been tried once. The limit of that: a session that got its circuit only after
  its file was read, from its day or from the driver, has no note either, and nothing on it says which build read it. It
  is not offered the line that came with the app, though that was never tried on it; **Start/Finish and Sectors…** on
  the session times it. One measured in a straight line is offered none.

**The circuit's sectors**, in the same sheet, are the circuit's whatever times the session
(`StartFinishEditor+Sectors.swift`). A line and sectors changed together are one `CircuitChange`, and one step.

- Changed alone, no session's laps are timed again, that of the sheet no more than the others: each is only read to be
  split (`CircuitRetimer.make` with no timing, `LogbookReferences.followSectors`). With the line, a session it times
  gets both in one reading (`followBoth`), and the others there are split.
- Gates are kept in the order they are placed and numbered as the best lap comes to them (`GateOrder`), with the time it
  does (`TimingPreview.gateTimes`). One it does not cross divides nothing, as in `Sectors.manualBoundaries`. Gates begin
  where the sectors before them did, and stay in the sheet while another division is tried.
- **What Undo puts back** (`KeptCircuit`): the line, with the turns pinned for it, and the sectors are each put back only
  where they are still as the step left them. A session's laps go back from memory whichever of the two was changed
  since; if that leaves it split otherwise than its circuit is, it is read once more for its sectors, in the background
  and with no step of its own. A session that was behind its circuit before the step is behind it again, and offered.
- **What Redo makes again** (`CircuitTimingStep.partsToMakeAgain`): each part that the step itself took back, where the
  circuit still has what was there before the step. Laps by a line that is the circuit's no more are never put forward.
  Where the line is not made again, the step's sessions keep the laps they have and are only read for their sectors.
  Where the sectors are not, the sessions the line times go forward from memory and are then read once for the sectors
  the circuit has. The bar says which part was not redone; with neither, nothing is, and it says that. The limit:
  a part is known by what it is, so one changed since and then set to the very same again counts as unchanged.

**The clip's picture** beside the line (`LinePicture`, `ClipStills`, MediaKit) is of the place touched last
(`SheetMarks.place(since:showing:)`): the dot, or a mark that was placed, moved, put back or chosen.

- **Which moment** (`LineMoment`): when the car crosses the mark on the lap the slider goes along, worked out between two
  samples, as 10 Hz is 4 metres at 150 km/h. A pass counts as a crossing does. The best lap begins and ends at the line,
  and with no laps the slider goes along the whole drive; so of the passes about as near to the mark's middle, the one
  closest to the moment shown last is taken, or the picture would jump between them.
- **Which clip** (`ClipsOnDrive`): the one running then, by `ClipRecord.start(inSession:)`, as Coaching and Analysis have
  it. One whose file is gone is named only where no other runs.
- **Always the exact frame.** The nearest keyframe is read four times as fast, and is up to half a second away: 20 metres
  at 150 km/h, which is what the driver is trying to see. One frame is read at a time and the newest place asked for is
  next, so a drag queues nothing. Until then the last picture stays, with the words of the moment it shows.
- **It is a still, not a player**, which would take the arrow keys and Space from the map.
- **It starts no line-up**, as opening the sheet changes nothing: `LogbookModel.placedClips` would, and what it finds is
  kept and followed by videos. Nor does it mount a disk for a clip. `ClipStills` alone holds the clips' files and lets
  them go when the sheet closes, after the frame being read has ended.

**Another configuration** (#983) means another line only for a session its circuit's line times:
`LogbookReferences.file(_:underConfiguration:)` files it and times it by that configuration's own line. With
none there, or one the car does not come round to, the session keeps its laps and the line they were timed by.
Each change reads the file, so `ConfigurationChoices` has them take turns, the last one chosen winning.

**What goes by a lap's number** does not survive a new timing. A video whose data does
not follow the Logbook's laps reads the file's own (`loadForVideo`), so it never takes the entry's `bestLapNumber` once a line times the entry
(`LogbookReferences.bestLapForVideo`). The Analysis and Replay windows find each chosen lap again by when it was
driven (`OfferedLaps`), and other sessions' coaching references to a lap of this one become its best.

### A circuit's definition from its card (#934)

The card's More menu and File (`CircuitDefinitionItems`) import a definition, export it, and put back the line and sectors the app
came with. Each makes one `CircuitChange`, the change the sheet makes, with more parts and no session in hand
(`CircuitRetimer.make(_:name:undo:)`): every session it reaches is read in the background.

- **Import** (`CircuitChange.importing`) takes from the file what is there and is not so already. A file with no turns or no edges
  leaves the driver's. One with no `sectors` key says nothing of sectors (`ReceivedDefinition.saysSectors`), nor does one with no line and
  three equal ones, as those are nobody's choice. The plan is the driver's own. Unlike the sheet, the line brings its count of first crossings,
  which new sessions begin with; a session that has laps keeps its own count.
- **`credit`** comes with whatever part of a file is taken, and none is ever erased by an import: two are both kept, "LapViz, MIT; Someone"
  (`TrackCredit`). Undo puts back the one from before, unless it was changed since: the step remembers the credit it left
  (`KeptCircuit.creditLeft`), as a definition that becomes the shipped one is laid over that and gets its credit too. Edges over a shipped definition are laid over it with
  whose they are, so the shipped credit and its corrections still come through.
- **The built-in** (`usingBuiltIn`) is the shipped line and sectors; turns and edges stay. Where the app ships none it is **Remove**
  (`removing`): the line goes, and the sectors are three equal parts. The sessions the line timed keep their laps and the note of the line
  that gave them, as a session does whose circuit is given another, and are not offered to be read again: there is no line to read them by.
  A configuration's sessions are timed by the usual layout's line, if there is one.
- **Undo** puts back each part, the turns and the edges among them, only where it is still as the step left it.
- **Whose a file is** is told by its circuit and configuration (`CircuitDefinitionFile`), never by where its line is. It is for the one the
  library would file it as, whatever its case, accents and punctuation, and is taken under the name kept here, which the sessions
  carry (`ReceivedDefinition.filed(as:)`).
- A question is asked where a session is timed or split again; else it is done. A file for elsewhere and Remove always
  ask, and there Return is Cancel (`CircuitQuestionKind`).
- **Set Start/Finish…** in the import report opens the sheet with the choice a first line has (`SessionTiming.Source.ofFirstLine`, which
  the editor goes by too): the circuit's where the app knows it and it has no line, else the session's own. The card opens it on the circuit's.
- With no session in hand a circuit whose numbered turns have a goal on them has them pinned from one of its own sessions
  (`CircuitRetimer.pins`, `includingItsOwn`), unless the file says what the turns are called.
- An export is `TrackLibrary.forSharing`, as a video's is: no plan, and no edges measured on a company's picture (#942).

### A circuit's configurations (#549)

Most circuits run more than one layout. They share some corners and not others, number their turns
differently and usually have different start/finish lines, so a lap of one says nothing about a
lap of another. Nothing published identifies one: Wikidata has layout items for about fifteen F1
circuits' historical layouts, without geometry, and a logger file carries a track name at most.

So a configuration is a **name the driver gives**, and it is part of the **key** everything about a
circuit is kept under: `Q112563` is Sonoma's usual layout, `Q112563|Club Course` its club course
(`CircuitKey`). The track definition, the Logbook's circuit row and card, the personal best,
Trends, goals and the plan all go by that key, so they split by configuration without each knowing
about configurations. The circuit's own key with no configuration is the usual layout — every
session, definition, goal and plan kept before configurations existed — so nothing moved.

**Which configuration a session drove is read from where its turns are** (`ConfigurationMatch`):
the session's best lap's corners against each configuration's pinned turn names, scored as the
turns matched out of the larger of the two counts. Above 75 %, and clear of every other
configuration, it is filed there; otherwise on the usual layout, where it would have gone before,
for the driver to move. Configurations with no named turns cannot be told apart and are never
chosen by themselves. A track day stays at the circuit: which configuration was driven is each
session's.

A point-to-point course timed in runs (#552) is already a layout of its own, keyed by the course,
so it takes no configuration: such a session has no **Configuration** field, and the configurations
of a circuit are never matched against one. Both share the venue's key (`LogbookFilter.venueKey`)
for the day they are on.

### The corner on the start/finish line

Numbering the corners of a square found three of four. The missing one sat on the start/finish
line, and the reason is worth recording: curvature is measured between consecutive samples *within
a lap*, so the turn between the lap's last step and its first is not between any two samples and
does not exist at all. Joining the two halves afterwards cannot recover a turn that was never
measured.

`CornerDetector` now closes the loop when the lap closes — the first and last points within a
couple of samples of each other — by computing that one wrap-around curvature and by running the
smoothing window round the ends. An open path (a point-to-point stage) is left alone. Corners come
back sorted by apex distance, which is the order they are met after the line and the order a
circuit numbers them.

Sonoma is unaffected: still exactly 12, because a circuit puts its start/finish on a straight.

## Sectors

A sector time is the difference between two distances into the lap. That is already implemented:
`Sources/TelemetryKit/LapComparison.swift` has `distanceIntoLap(at:lap:distance:)` and
`time(atDistance:in:between:and:)`, which drive the existing lap and speed deltas. `LapDetector`'s
`FinishLine` already documents itself as working for "a start/finish (or sector) line"; what is
missing is storing more than one line per input.

Four modes, user-selectable, because no single one suits every venue:

| Mode | Behaviour | Best for |
| --- | --- | --- |
| **Equal distance** (default) | Split the reference lap's distance into N parts, 3 by convention | Anything, with zero setup. Sector times only need to be *consistent* lap-to-lap to answer "where did I lose time" |
| **Corner-aware** | Boundaries on the straights between corner groups detected from curvature | A sector never splits a corner, so the times are more diagnostic |
| **Manual** | Lines the driver places | Matching an official timing split, or a venue with an unusual layout |
| **From a track definition** | Whatever was saved or shared | The second visit to a circuit, and the community route |

Equal-distance is the default because it is the only one guaranteed to work — on an autocross, a
point-to-point stage, or a circuit nobody has mapped.

### What was built

`Sources/TelemetryKit/Sectors.swift`. Every mode resolves to the same thing: **boundary distances
into the lap**, measured once on a reference lap (the session's quickest full lap) and then applied
to every lap by distance travelled. Manual gates are no exception — a gate becomes the distance at
which the reference lap crossed it.

Distance rather than geometry throughout, deliberately. A gate the car drove around on one wide lap
would otherwise lose that lap's sector entirely, and the two automatic modes have no gates to cross
in the first place. The cost is that a sector boundary is a distance, not a place, so a lap driven
appreciably longer than the reference has its boundaries fall slightly early — 0.9 m of lap-to-lap
spread on a 4 km lap makes that immaterial here.

Corner-aware snapping has one rule worth keeping: **a boundary never moves more than half a
sector**. A circuit whose straights all bunch in one place would otherwise give one enormous sector
and two tiny ones, which says less about the driving than an equal split does.

Sector times give the **theoretical best lap** for free: every sector's best added together, the lap
the driver has already shown they can do. On the reference Sonoma session it is 1:54.54 against a
best lap of 1:56.88, the three best sectors coming from laps 2, 3 and 6.

### Seeing them

A **Sector Times** display object (`Sources/RenderKit/SectorPanelRenderer.swift`) draws the lap in
progress one cell per sector: finished sectors show what they took and how that compares, the
sector the car is in shows its running time in the highlight colour, and sectors still to come are
blank — the way a timing screen fills in across a lap. The theoretical lap sits on the end.

A delta that rounds away to `0.00` is drawn in the text colour rather than red. The lap holding a
best sector always shows exactly that, and painting the best lap red on the last digit of floating
point is the sort of thing a driver notices and stops trusting.

Where the sectors come from is set on the **data input**, not on the panel: one file, one set of
sectors, however many panels read them.

### Corner detection

`Sources/TelemetryKit/CornerDetector.swift`, shared by the corner-aware mode and (later) corner
numbering on the track map. The trace is resampled to a fixed 5 m spacing — which is what makes the
result independent of the logger's sample rate — then heading change per metre is smoothed over
25 m, and maximal same-signed runs above a curvature threshold become corners. Runs the same way
less than 40 m apart merge, so an esses is one corner and not four.

A corner's apex is the middle of the stretch where the smoothed curvature is within 2 % of its
peak, not the single highest sample: a constant-radius bend has no single tightest point, and the
highest sample of a flat plateau is whichever end floating point favours, which put the number on
the map at one end of such a bend and the coaching brake point a bend's half-length out (#318).

**Validated against the reference session: it finds exactly 12 corners on a lap of Sonoma Raceway,
which has 12 turns.** The two 180°-plus readings are the Carousel and the final hairpin.
`onboard probe <file> --corners` prints them.

## Start/finish

More exists than it appears. `DataInputInspector` already has a "Detect laps from a start/finish
line" toggle, a **"Use Current Preview Position as Start/Finish"** button, and fields for latitude,
longitude, heading, half-width, heading tolerance and warm-up crossings to ignore.

**In the Logbook** a file is timed by the first of: the laps it counted, the start gate it recorded, the line
of the circuit's configuration it was driven on (#934, #983). The order is the driver's decision: a line that
ships with the app or was saved once never changes lap times a logger gave. The session keeps a copy of the
line and the sectors it was read with, so moving the circuit's does not lose its laps. `docs/logbook.md`,
"What timed a session's laps", has the rules.

What #66 adds — all of it shipped:

- **Place and rotate it on the track map**, rather than typing coordinates. The map already
  projects the trace, so the geometry is there.

  The projection is the one thing both sides must agree on, so `TrackProjection` moved to
  `Sources/RenderKit/TrackProjection.swift`, became public, and gained the inverse
  (`coordinate(at:in:)`) the editor needs. A second copy of that arithmetic in the app would drift
  the first time either side changed its padding. `TrackMapEditing` holds the rest as pure
  functions — where the line's ends are, what a click grabbed, where a drag left it — so the
  geometry is tested without a window and `GizmoView` is left with nothing but mouse events.

  **The gizmo draws; the renderer does not.** Placing a line is an editing affordance and never
  reaches the exported video, so turning the mode on cannot change how a project renders.

  Distances use `LapDetector`'s own metres-per-degree constants, so the line drawn is exactly as
  wide as the line that detects the crossing. **The handles are the exception**: 25 m across a 4 km
  circuit is a few points on screen and both ends land under one click, so they move out to arm's
  length while the line keeps its true width.
- **A first guess from the data** — the trace shows where laps repeat, so a session opens with
  something workable and the driver corrects rather than authors.

  Offered as a button, and applied automatically **only** to a data file just added that brought no
  laps of its own. A file with lap numbers already knows better, and overruling it would be worse
  than saying nothing.

  `Sources/TelemetryKit/StartFinishFinder.swift`. Two routes, in order of how much they know:

  1. **The file's own laps.** A logger that records a lap number already knows where the line is —
     it is wherever the first complete lap began. Nothing needs deriving. On the reference
     RaceChrono session this reproduces the hand-found line **exactly**: 38.16155, −122.45467,
     heading 308°, giving 8 laps whose lengths agree to 0.5%.
  2. **The trace.** Otherwise try forty points around the circuit, skipping any where the car was
     below 40% of its top speed — which throws out the pit lane, the paddock and the moments it
     was parked — and keep the one whose laps come out most consistent.

  Consistency is measured on lap **distances**, not times, as a fraction of the median. And a
  candidate that finds *more* laps only wins when it is at least as consistent, so a line the car
  crosses twice a lap cannot buy its way in on count alone.

  A derived line is not the same place as the hand-found one — any point on the circuit is a valid
  start/finish — and it does not need to be. It needs to give the same laps, which on the
  reference session (lap numbers stripped) it does: 7+ laps within 5%.
- **Remember it per circuit**, which is what identification unlocks: set once per venue, not once
  per session.
- **Export and import track definitions** — line, sectors and circuit name in one file. Since no
  licence can give us sector data, a definition drivers pass around is the only route to a shared
  library, and being contributor-owned it carries no licensing problem at all.

  `.onboardtrack`, declared as `com.freedenizen.onboardstudio.track`. The library was already a
  directory of separate files precisely so one could be attached to a message, so export and import
  are the existing `TrackLibrary.write(_:to:)` and `read(from:)` behind a panel. A venue the
  bundled list has never heard of — a club circuit, an airfield, a car park — exports under the
  input's own name and its recorded position, because such a definition is exactly as worth sharing
  as one for Silverstone.

  **Importing applies on the spot**, where `applyPendingTrackDefinition` deliberately does not:
  choosing a file from a panel is the driver asking for this project to change, and merely opening
  a saved project is not.

## What the formats carry

Surveyed because if a logger already records the start/finish line, reading it beats asking the
driver to redraw it.

| Format | Session / track metadata | Laps | Start/finish or sector **line** geometry |
| --- | --- | --- | --- |
| **Racelogic VBO** | `[comments]` free text, device and firmware info | Yes | **Yes — the only one.** A `[laptiming]` section holds `Start` / `Split` / `Finish` entries, each a pair of lat/long endpoints defining a gate across the track, plus a label |
| RaceChrono `.rcz` | `trackName`, `trackId`, `optimalLaptime`, `bestLaptime` | Yes, with an `isInvalid` flag per lap | No |
| RaceChrono CSV | `Track name`, session title, created date | Via `lap_number` | No |
| Garmin FIT | `sport` / `sub_sport`, a bounding box; **no free-text venue name** | `lap` messages with start/end *positions* and a `lap_trigger` enum | No — single points only, never a gate |
| TCX | `Course/Name` (a route name, not a venue) | Yes, native `Lap` and `CourseLap` | No — begin/end points per lap only |
| GPX | `metadata/name`, `trk/name` | **No native concept**; `trkseg` is sometimes misused for it | No |
| MoTeC `.ld` / `.ldx` | venue, vehicle, driver, event, comment (reverse-engineered) | `.ldx` holds lap time markers | Not found — markers appear to be times, not coordinates |
| AiM `.xrk` | Closed; reachable only through AiM's own DLL | Yes, from a beacon or derived from GPS | Not found |
| TrackAddict CSV | A separate free-text notes file | Needs GPS; the line is set downstream in RaceRender | No |
| Harry's LapTimer CSV | A lap-summary file with **sector split times** | Yes | No — times, not geometry |
| NMEA | None | None | None |

Three things follow.

**VBO `[laptiming]` is the only real interchange for circuit geometry.** Racelogic's Circuit Tools
and Harry's LapTimer both read and write it for exactly this purpose, which makes it the closest
thing to a de facto standard. Worth parsing (#69) — `VBOImporter` currently reads `[header]`,
`[column names]` and `[data]` and silently ignores every other section.

**But it will not help a RaceChrono user.** RaceChrono's own manual states the start/finish line is
*not* exported when writing VBO, so even that route leaves the reference session without a line.
This is why deriving a first guess from the trace (#66) matters more than any import path.

**Caveat on the VBO detail.** Racelogic's specification page could not be fetched directly — it
returns 403 — so the exact field order and sign convention within `[laptiming]` come from cached
secondary text, not a read of the spec. Validate against a real VBOX file before trusting a parser.
There is no real VBO in `Tests/Fixtures`; `session.vbo` is synthetic and has no `[laptiming]`
section. The longitude convention itself is confirmed and already handled: VBO stores minutes with
**west positive**, and `VBOImporter.mapping` already negates it.

## Deliberately not doing

- **Bundling OpenStreetMap geometry** — see above.
- **Querying Overpass at runtime** — it is documented as a low-volume manual-use service, and a
  widely installed desktop app polling it is exactly the pattern its operators ask people not to
  build.
- **Shipping a circuit database with sectors** — none exists under a compatible licence.
