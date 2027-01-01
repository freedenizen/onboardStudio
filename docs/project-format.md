# Project file format

The interface calls this document a **video** (Finder: *Onboard Studio Video*); the file, its keys,
the code and the command line keep the word *project*.

A project is a package directory `Name.onboardproj/` containing `project.json`. Media and data
files are referenced by path; relative paths resolve against the package directory. A bare
`project.json` elsewhere works too (paths resolve against its directory).

`project.json` is the `Project` type from `Sources/ProjectModel` encoded with `JSONEncoder`
(sorted keys, pretty printed). `schemaVersion` is checked on load; older versions are migrated in
`Project.migrateIfNeeded()`, newer ones are rejected.

## Opening a project never changes how it renders

A project saved by an earlier build keeps the values it had. New defaults, new inheritance and new
automatic behaviour apply only to projects created after the change. A driver who opens last
season's project sees the video they exported, not a reinterpretation of it.

There are two ways to hold that line, and the difference between them is worth understanding
before reaching for either.

### A decode default, for a field being introduced

A non-optional field whose `init(from:)` default differs from its memberwise default does
distinguish old files from new ones, and the codebase relies on it. `TimerParams.deltaReference`
is constructed as `.sessionBest` but decodes as `decodeIfPresent(…) ?? .bestLap`; because the
field is non-optional and the encoder is synthesised, **every build that has the field writes the
key**, so an absent key can only have come from a build that did not. The shipped test
`deltaSettingsKeepOldFilesUnchanged` asserts exactly that, and the `timer` row below records the
resulting behaviour.

What it carries is **one bit**: this file predates the field. That bit never becomes ambiguous —
but it is also all there is, and the fallback is a single slot holding one prior value. Three
things follow.

- **A later change to the memberwise default is fine.** Files written since the field existed
  carry the key explicitly, so they are unaffected, and the fallback goes on meaning what it
  always meant.
- **Changing the fallback itself is not.** It is the only record of how the app behaved before
  the field existed; rewriting it retroactively changes what every pre-field project resolves to,
  which is the thing this section exists to prevent.
- **It cannot tell two post-field builds apart.** They both wrote the key. Anything that needs to
  treat, say, a 0.20 file differently from a 0.22 one has nowhere to put that, and a nested type's
  `init(from:)` cannot see the document's `schemaVersion` either.

The field must also be genuinely always-written. An optional property, or a custom `encode(to:)`
that omits defaults, makes absence mean two things at once and the mechanism stops working.

Introducing a field is therefore the safe case, and the common one: absence is unambiguous, and
if nothing in an older project drew the value, the default cannot change how that project renders
at all.

### A migration, for anything else

Anything that changes an existing default, or that a nested decoder cannot decide alone, belongs
in the migration:

1. Add the new field with the default a *new* project should get — `automatic`, `nil`, inherit.
2. Step `Project.currentSchemaVersion` by one.
3. In `migrateIfNeeded()`, for documents at the old version, write the old behaviour in explicitly:
   set the field to the value that build used to apply, so what was implicit becomes stated.

A change that alters a default ships a fixture project saved before the change, asserting it still
resolves to the old values.

### Migrations so far

- **Schema 2, template and style format 2 (#156).** Graphs gained `playheadPosition` and
  `showPlayheadLine`, and new ones sit in the middle with a line. A graph in a project at schema 1,
  or in a template or style at format 1, is set to `playheadPosition` 1 and `showPlayheadLine`
  false: the right edge with no line, as every graph drew before.
- **Schema 3 (#464).** *Automatic* changed its meaning for speed. Where every level defers, a file
  that recorded metres per second is now shown in the region's road unit, and coaching notes are
  written in the region's units; before, the speedometer read m/s and the notes were metric
  unless the app was set to mph. A project at schema 2 or earlier is given
  `settings.legacyAutomaticUnits` true, which keeps both as they were. Templates and styles carry
  no such setting and need no step: a project made from one is a new project.
- **Schema 4 (#477).** A RaceChrono file's first lap is read where it begins: from the archive's
  own start for it, and as a whole lap from a CSV whose lap column is blank until the first
  crossing. Before, the archive's first lap ran from the start of the log and the CSV's was
  partial. Every data input of a project at schema 3 or earlier is given `legacyFirstLap` true,
  so its lap numbers, counts, best lap and deltas stay as they were. A data file added to such a
  project afterwards is a new input and is read the new way.
- **Schema 5 (#585).** Only the corners most of a session's complete laps agree on are corners: a
  kink the reference lap finds and most laps do not is not numbered on the track map, does not
  split a corner-aware sector, and is not coached. Before, every corner the reference lap found
  was one. Every data input of a project at schema 4 or earlier is given `legacyCornersPerLap`
  true, so its map, sectors and coaching keep the corners they had.
- **Schema 6 (#598).** A corner most of a session's laps find is a corner of the reference lap too,
  placed where that lap drove the bend, though the reference lap did not turn enough there to find
  it. At schema 5 the laps only took corners away. Every data input of a project at schema 5 is
  given `legacyCornersOnlyDropped` true, so its corners stay as they were; one older still has
  `legacyCornersPerLap` from schema 5's step, which reads every corner as the reference lap finds
  it.
- **Schema 14 (#828).** The Grip Used attribute reads, on a lap whose recorded Lateral G and
  Longitudinal G do not follow the car's motion from the GPS, the G the GPS says, and learns the
  session's grip from those, where it read every sample as recorded. An object bound to it draws
  that into the video, so every data input of a project at schema 13 or earlier is given
  `legacyGripUsedUnchecked` true, and draws what it did.
- **Schema 15 (#830).** Coaching reads grip with every lap's lateral G counting a turn right
  positive, measured against the GPS path, where it read each lap's lateral G the way its logger
  counted a turn. A Corner Callout's grip notes are read without a car's limit, against the
  envelope the two laps reach; a lap set there against a lap of another session whose logger
  counts the other way (an ISO 8855 logger such as RaceChrono against one that counts a right turn
  positive, or G read from the GPS) was read mirrored, so every data input of a project at schema
  14 or earlier is given `legacyGripTurnsAsRecorded` true, and its callouts draw what they did. It
  covers only that reading: Coaching against the car's limit (the Coaching window) reads every lap
  right positive whatever the schema, and a comparison within one session reads the same either
  way.
- **Schema 13, template and style format 4 (#819).** A track map writes each corner's number
  beside the line, on the outside of its bend where there is room, and clear of the other numbers
  and the sector ticks' numbers, where it centred each on its apex — on the line, and over each
  other where two turns are close. Every track map of a project at schema 12 or earlier, and of a
  template or style at format 3 or earlier, is given `legacyCornerLabelsOnApex` true, and draws its
  numbers where it did.
- **Schema 16, template and style format 5 (#862).** A track map keeps each corner's number by its
  own bend: one that the placement of schema 13 put nearer another stretch of the outline than its
  own bend, pushed there by a neighbour's longer name, is placed again by its bend. A map whose
  numbers all stood by their bends draws exactly as it did. Every track map of a project at schema
  15 or earlier, and of a template or style at format 4 or earlier, is given
  `legacyCornerLabelsInTurnOrder` true, and places its numbers in turn order as it did; one that
  also has `legacyCornerLabelsOnApex` still centres them on their apexes. The flag has no control:
  a track map added to such a project is a new map and keeps its numbers by their bends.
- **Schema 17 (#921).** A RaceChrono `.rcz` archive's vehicle channels have the names RaceChrono's
  CSV gives them (`rpm`, `brake_pressure_front`) and fill the attributes the CSV's columns fill,
  and an OBD-II device's are `obd`, where every one was a number on the CAN bus (`canbus_10024`). A
  gauge that had no data would start to draw, and a mapping or an object that names a number would
  lose it, so every data input of a project at schema 16 or earlier is given
  `legacyNumberedChannels` true and reads its archive as it did — and so do the personal best and
  the coaching reference its video draws from the Logbook. In a new project an object from a
  template, a style or another project that names a channel by its old number is given the
  channel's name when it is bound, and an attribute mapping that names the old column still finds
  it.
- **Schema 18, template and style format 6 (#918).** A track map can draw its track as a road between
  the circuit's measured edges (`showRoad`), from a copy of them in the data input (`trackEdges`).
  Neither existed before, so every track map of a project at schema 17 or earlier, and of a template
  or style at format 5 or earlier, is given `showRoad` false, and every data input `trackEdges` none:
  the map draws the line it drew, and the inspector offers the circuit's edges.
- **Schema 19 (#930).** A clip can follow the Logbook's line-up with its session (`logbookClip`,
  below). Before, every clip and data file had a sync of the project's own, whatever the Logbook
  said of the same clip. No clip of a project at schema 18 or earlier follows: each has
  `logbookClip` taken away, should there be one, and keeps its `sync` to the last digit. A build
  before this one does not open a project at schema 19, so it cannot change a sync and save it
  beside a link it knows nothing of.
- **Schema 20 (#933).** A data file can follow the Logbook's attribute mapping for its session
  (`logbookMapping`, below). Before, every data file was read through its own mapping, then the video's,
  then the one in Settings, whatever the Logbook had for the session or its car. No data file of a project
  at schema 19 or earlier follows: each has `logbookMapping` taken away, should there be one, and keeps
  the chain it had. A `logbookEntryID`, which such a file may well have, does not say that it follows, so
  a mapping given to its car later never reaches it. A build before this one does not open a project at
  schema 20, so it cannot draw one without the copy, nor save it with the copy left behind.
- **Schema 21 (#1002).** A RaceChrono `.rcz` archive of a session that was stopped and resumed is
  read whole: every recording, the laps of each with their data, and distance carried on from one to
  the next. Before, only the first recording was read, and the laps of the later ones were listed
  with nothing recorded in them, each partial. The session's best lap, its lap count, its distance
  and its length are what a timer, a delta or a stat card shows, so every data input of a project at
  schema 20 or earlier is given `legacyFirstRecordingOnly` true and reads such an archive as it did.
  An archive recorded in one go, and every other format, reads the same either way.
- **Schema 22 (#934).** A data file can follow its session's laps in the Logbook (`followsLogbookLaps`,
  below). Before, every data file was timed by its own laps, or by the line, the sectors and the turns set
  in the video, whatever the Logbook said of the same session. No data file of a project at schema 21 or
  earlier follows: each is given `followsLogbookLaps` false, whatever the file says, and keeps its laps,
  their numbers, its sectors and its turns. A `logbookEntryID` does not say that it follows, so a line
  chosen for the session or its circuit later never reaches it. A build before this one does not open a
  project at schema 22, so it cannot change a file's line and leave it marked as following.
- **Schema 23 (#935).** A data file can be worked on as its session is in the Logbook (`followsLogbookProcessing`,
  below): its smoothing, its resampling, speed and heading from GPS and its calculated fields. Before, those were always
  the video's own, and smoothing and resampling reached the positions, so the map's line and the lap times too. No data
  file of a project at schema 22 or earlier follows: each is given `followsLogbookProcessing` false, whatever the file
  says, and keeps its settings and what they do to its positions. A `logbookEntryID` does not say that it follows. A
  build before this one does not open a project at schema 23: it would smooth the positions of a file that follows.
  The same step gives each `isProcessingUnanswered` true: its settings are its own because there was nothing else, not
  because its driver chose that, so the editor asks. Nothing that is drawn or read turns on that field. Schema 23 was in
  no release before the field was, but builds of `main` between the two wrote projects without it. There a file with
  settings of its own can be one whose driver chose them or one that was never asked, and nothing says which: it keeps
  them and is not asked, and can be changed in the inspector.
- **Schema 24 (#936).** The file of a session's other logger can lie beside the session's own file as the Logbook has the
  two lined up (`followsLogbookLineUp` and `logbookLineUp`, below). Before, it was lined up in the video alone. No data
  file of a project at schema 23 or earlier follows: each is given `followsLogbookLineUp` false and no `logbookLineUp`,
  whatever the file says, and keeps its `sync`, its mapping and its settings. A `joinedLogbookEntryID` does not say that it
  follows. A build before this one does not open a project at schema 24: it would read such a file through a mapping whose
  rows are for the session's own file too, and could move one of the two away from the other.
  The same step gives each file with a `joinedLogbookEntryID` `isLineUpUnanswered` true: it was lined up in the video
  because there was nothing else, so the editor asks. Nothing that is drawn or read turns on that field. Schema 24 was in no
  release before the field was; a file that a build of `main` between the two wrote is not asked about.
- **Schema 26 (#937).** The corners marked as traffic or driven under a flag are marked on the data file's session in the
  Logbook, where Coaching keeps them, and a video has a copy of those (`sessionTraffic`). Before, a video had marks of its
  own in `coaching.traffic`, and a mark changes the video: a Corner Callout on that corner, the opportunities, the
  consistency. So every data input of a project at schema 25 or earlier is given `legacyOwnTraffic` true and reads the
  video's own marks, or none, whatever is marked in the Logbook.
- **Schema 25 (#1004).** In a RaceChrono CSV of a session that was stopped and resumed, the lap being
  driven at each stop ends there, unfinished. Before, it ran on through the paddock to the first
  crossing after the resume, and could be the session's best lap and the only one counted whole. A
  timer, a delta or a stat card shows those, so every data input of a project at schema 24 or earlier
  is given `legacyLapsAcrossStops` true and times such a file as it did. The laps of a resumed `.rcz`
  whose list gives a number twice also keep those numbers, where a new input counts them on. A file
  recorded in one go, and every other format, reads the same either way.
- **Schema 12 (#818).** Coaching's gap between two laps is the difference of the two lap times
  printed beside it, where it was the delta where the reference lap ended on the track, a few
  hundredths short when the lap ran longer. And Coaching checks the mapped Lateral G and
  Longitudinal G against the car's motion from the GPS, and reads grip and braking from the GPS
  when they do not follow it. The debrief's title card draws the gap, and Corner Callouts draw the
  notes, so every data input of a project at schema 11 or earlier is given
  `legacyGapAtReferenceEnd` and `legacyMappedGUnchecked` true, and its coaching reads as it did.
- **Schema 11, template and style format 3 (#792).** Three things drawn into the video say what they
  mean. Speed is labelled `km/h`, as every screen of the app spells it, where it was `kph` — on a
  gauge, a bar, a Text Data readout, a Stat Card, a lap panel and a map's legend. Coaching drawn
  into the video (a Corner Callout's notes and the sample card it draws without data, a script's
  `data.reference.phrase`) calls the session's best lap *your session best*, where it said *your
  best lap*, which read as the day's best that the Logbook's star marks. A timer's Best mode shows
  the session's best lap from the first frame (`bestLap` `session`), where it showed the best lap
  completed so far, so a video of the best lap showed another lap's time until it ended. A project
  at schema 10 or earlier is given `settings.legacyKphLabel` and `settings.legacyBestLapPhrase`
  true, and each of its timers `bestLap` `soFar`; a timer in a template or style at format 2 is
  given `soFar` too. The two settings are the project's, so a template applied to a new project
  draws km/h and the new phrase.
- **Schema 10 (#780).** A data input leaves the speed recorded where the GPS was unsound (its
  session's `gpsQuality.unsoundStretches`: no full fix, or within the jump margin of a position
  that jumped) out of what objects show: a stretch no longer than `unsoundBridgeSeconds` (3 s by
  default) is bridged from the sound readings either side, a longer one has no reading, and a
  Stat Card's top speed is the highest sound reading. It covers speed, `speedDelta` and the
  calculated fields worked out from either. Every data input of a project at schema 9 or earlier
  is given `legacyUnsoundSpeedShown` true, so its objects show every reading and its Stat Card
  the raw maximum. A file with no such stretch reads the same either way.
- **Schema 9 (#699).** A speed dial's or bar's scale carries the unit its numbers are in
  (`scaleUnit`), and is converted when it is drawn in another — the same speeds at its ends,
  rounded outwards to round labels, its zones with them — so a unit changed in Settings, where
  there is no edit of the project to take the scale along, still leaves a sensible dial. Before,
  the numbers stood in whatever unit was drawn: 0–140 was 0–140 in km/h too. Every gauge and bar
  of a project at schema 8 or earlier is left without a `scaleUnit`, which draws it as written,
  as those builds did; it gains one when its unit or its scale is next edited.
- **Schema 8 (#558).** Coaching reads how much of the car's grip each corner used, and its notes
  say where braking stopped before turning. Corner Callouts draw those notes into the video, so
  every data input of a project at schema 7 or earlier is given `legacyNoGripNotes` true, and its
  callouts say nothing of grip.
- **Schema 7 (#555).** Coaching says a distance only as closely as the session's GPS can place it
  ("≈ 25 m" from a phone logging once a second), judges no difference finer than that, and reads
  no brake point in a corner a GPS dropout runs through. Corner Callouts draw those notes into
  the video, so every data input of a project at schema 6 or earlier is given
  `legacyExactDistances` true, and its callouts keep their distances to the metre.

Not every change to how grip is read needs a step. #859 changed how the Logbook learns a session's
grip and a car's range: a sample standing well above what the lap's other source says (the GPS
for the logger's G, the logger's G for the GPS) is left out, a direction needs more driving for a
reach of its own, and the top of the range is what two sessions came near rather than the most one
showed. That reading is the Logbook's and the Analysis window's alone. What a project draws — the
Grip Used attribute, read against the session's own envelope, and a Corner Callout's grip notes,
read against the two laps' own — still learns its envelope from every sample, so a saved project
renders as it did and the schema stays at 15.

### This covers `project.json` only

`Project.migrateIfNeeded()` is called from one place: the static `Project.decode(_:)`. It is
`mutating`, so it cannot run inside `init(from:)` at all — which means **decoding a `Project` any
other way skips migration entirely**. Nothing does today; everything goes through
`Project.decode(_:)` or `ProjectPackage`. Reaching for `JSONDecoder().decode(Project.self, …)`
directly would quietly opt out.

The user's templates are `.onboardtemplate` files in
`~/Library/Application Support/OnboardStudio/Templates`, one per template, the file named for the
template (`name` inside is kept the same; renaming moves the file). Import names a template after
the file it came from.

Templates (`.onboardtemplate`) and object styles (`.onboardstyle`) embed the same `DisplayObject`
and params types and carry their own `formatVersion`. Applying a template replaces
`displayObjects` wholesale and applying a style replaces an object's whole `kind`, so the rule
above reaches them by a different door — and since #124 they have the same seam:
`ProjectTemplate.migrateIfNeeded()` and `ObjectStyle.migrateIfNeeded()`, each called from that
type's `init(data:)`, each stepping `formatVersion` one at a time.

**They are better placed than `Project` in one respect:** `init(data:)` is the only way either is
read anywhere — the template store, both file panels, the style pasteboard and
`onboard render --template` all go through it — so there is no second door. Reaching for
`JSONDecoder().decode(ProjectTemplate.self, …)` directly would opt out silently, and a test
asserts the seam rather than the convention.

`Tests/Fixtures/fixture.onboardtemplate` and `fixture.onboardstyle` are **frozen files**, not
rebuilt from current code, holding deliberately non-default values on the types most likely to
move: a track map's `trace`, a timer's `deltaReference`, a gauge's `speedUnit`, a bar's
`fillFromZero`. `TemplateStyleMigrationTests` asserts what they resolve to.

**A failure there is the signal, not the problem.** It means a default moved on a type a template
can carry; the answer is a migration pinning the old value, never regenerating the fixture.

```json
{
  "schemaVersion": 6,
  "settings": { "outputWidth": 1920, "outputHeight": 1080, "frameRate": 30, "duration": null,
                "framing": { "zoom": 1, "centerX": 0.5, "centerY": 0.5, "crop": { "top": 0, "left": 0, "bottom": 0, "right": 0 } },
                "overlayOpacity": 1, "speedUnit": "automatic", "attributeMappings": {},
                "legacyAutomaticUnits": false },
  "export": { "codec": "h264", "width": 1920, "height": 1080, "frameRate": 30, "videoBitrate": 16000000,
              "audioBitrate": 192000, "audioSampleRate": 48000, "audioChannels": 2 },
  "inputs": [ … ],
  "displayObjects": [ … ]
}
```

`details` (optional, #74) is what the project is of:
`{ "track", "car", "driver", "event", "session", "date": "2026-08-23", "extras": [{ "id", "name", "value" }] }`.
Every field is text; `date` is a calendar day (`yyyy-MM-dd`) rather than an instant, so it reads
the same in any time zone. A `text` object's `text` names them in braces — `{track}`, `{Tyres}`,
matched without regard to case — and they are filled in when the object is drawn. A key with no
value is left in its braces, which is why a project saved before details existed (it has none)
draws its text exactly as it did, with no migration. Details are not part of a template.

`lapComparison` (optional, #154) compares two laps:
`{ "lap": { "dataInputID", "videoInputID", "lap": 3 }, "comparedLap": { … "lap": 4 }, "layout": "sideBySide" | "stacked" }`.
The project plays `lap`; `comparedLap` — from the same inputs or others — is kept level with it by
the fraction of the lap covered, and objects with `followsComparedLap` show it. Absent means not
comparing, which is what every project saved before it was. A timer's `deltaReference`
`comparedLap` measures against it (falling back to `sessionBest` without a comparison).
`comparedSplice` (optional, #328: `fastestRolling` | `compositeOptimal`) makes the compared side a
spliced lap of `comparedLap`'s data input — its picture cut from the laps it came from, jumping at
each join — and `comparedLap.lap` a placeholder; absent means the lap itself.

`coaching` (optional, #321) is what the video compares its laps with. The Coaching window reads the session's own choices from
the Logbook instead (#937), and this only for a data file the Logbook has no session of:
`{ "dataInputID", "lap": 5, "reference": { "sessionBest": {} } | { "lap": { "_0": 3 } } | { "fastestRolling": {} } | { "compositeOptimal": {} } | { "otherInput": { "dataInputID", "lap": 2 } } | { "logbook": { "entryID": <uuid>, "lap": 4 } } }`
(`logbook`, #352: a logbook entry at the same circuit, its `lap` or, absent, its best lap; read on demand).
`alignByPosition` (optional, #333, default false) lines two laps of one session up by place rather than
metre for metre, for laps driven on different lines; absent means off, how every earlier reading was made.
`traffic` (optional, #571, default empty) is the stretches of `dataInputID`'s session the driver marked
as held up by another car or a flag: `[{ "id": <uuid>, "start": 312.5, "end": 330.0, "kind": "traffic" | "flag" }]`,
in seconds of the data file's own time (the timebase trim keeps). The coaching leaves the corners they
cover out of the opportunities and the consistency figures, and a Corner Callout on such a corner says
only what happened. Absent means no marks, which reads every corner as every earlier build did.
Since schema 26 (#937) they are the marks of a data input with no session in the Logbook, or one that was relinked
(`mappingDetached`), or has `legacyOwnTraffic`; any other input has a copy of its session's in `sessionTraffic`.
`dismissedTraffic` (optional, #572, default empty) is the stretches of the same session whose traffic
suggestion the driver answered **Not Traffic**: `[{ "start": 210.0, "end": 224.5 }]`, in the same
seconds. The Coaching window does not suggest a corner again when a dismissed stretch covers half of
it. Suggestions change no reading and no render, so absent (none dismissed) needs no migration.
`lapMarks` (optional, #554, default empty) is the laps of `dataInputID`'s session the driver said do not
count, for a data input with no Logbook entry (`logbookEntryID`); one that has an entry keeps them on
the entry, so the Logbook and the project read the same marks:
`[{ "id": <uuid>, "time": 123.4, "reason": "traffic" | "flag" | "offTrack" | "other" }]`, `time` being a
moment inside the lap (its middle when marked) in seconds of the data file's own time, so the mark stays
with its driving when the laps are found again from another line. Only the Coaching window and
`onboard coach` read them: the best, optimal and rolling laps, the consistency and the default lap
leave those laps out. The compile never puts them on the session it renders, so a project's video
counts every lap whatever the marks say, and absent (none) needs no migration.
`lap` absent follows the playhead. It is kept with the project so the same analysis comes back on
reopening; the reference and the marks are also what the Corner Callout, the Track Map's coaching
options and the corner exports read. Absent means nothing has been chosen for this project, which draws the session's
best. A project whose first data file is a session of the Logbook begins with that session's `lap`, `reference` and
`alignByPosition` (#937), unless the Logbook does not know what timed the session's laps, whose numbers these are, or the
file was not added from the Logbook and *Enter files and clips in the logbook when they are added to a video* is off, so that it is not known to be the
session's. Nothing in the file ties the two together afterwards. No schema step goes with that: a saved
project's field draws what it did.

`plan` (optional, #330) is what to try next session, in a project saved before the plan was the circuit's alone (#937):
`{ "experiments": [{ "id", "cornerLabel": "4", "text": "…" }], "fromLap": 5, "referencePhrase": "your best lap", "made": <date> }`.
A plan is kept as the same structure in `plan` on the circuit's `.onboardtrack` definition, and nowhere else. The
app no longer writes the field. One that is in a file stays there, and changes no render. The Coaching window shows it
while the circuit is not known, as there is nowhere to keep another then. Its presence is what tells an earlier project
apart, so no schema step goes with this.

`isPlanAnswered` (always written, #937) is `true` once the driver has said whether the plan in the file is to go to its
circuit, or has closed that question: the editor asks once, where the circuit has no plan or one with an earlier `made`. A
record, like `exported`: set with no step in Undo, and undoing an edit keeps it. `plan` stays in the file whatever the
answer. Absent in a file saved before, which reads as `false`. It changes no render, so no schema step is needed.

`answeredTraffic` (always written, #937) lists the sessions, by their ids in the Logbook, for which the driver has said whether
a video with traffic marks of its own is to follow (`legacyOwnTraffic`), or closed that question; default empty. A record
that Undo keeps, and no part of the picture.

`exported` (always written, #793) is `true` once a video has been exported from the project. It
is what ticks Getting Started's **Export** step and keeps it from being the next step when the
project is opened again. A record of what happened to the project rather than part of what it
draws: an export finishing sets it with no step in Undo, undoing an earlier edit keeps it
(`Project.keepingRecords(of:)`), and the document is marked edited so it is saved. Absent in a
project saved before it existed, which reads as `false` — Export still to do, as such a project
said when it was opened by those builds. It changes no render, so no schema step is needed.

`draftName` (optional, #845) is what a project made from a Logbook session is called until it is
saved: the session as the Logbook lists it, with the time it began — the window's title and the
name Save suggests. Kept in the document so a project brought back after the app ended, from its
autosaved copy, has the title it had rather than the shorter one its Details give. A record like
`exported`: set with no step in Undo, and undoing an earlier edit keeps it. It is written only while
the project has no file. Once it has one — saved for the first time, saved elsewhere, or opened from
one — the file names the project, and the name is let go from the open document without marking it
edited, so a duplicate is not called by it and the file drops it when next saved. Absent in every
other project, which is called by its Details as before. It changes no render, so no schema step is
needed.

`settings.typeface` (optional, `{ "family", "face" }`) is the font for every object that has not
chosen its own `typeface`; absent means the built-in fonts.

`settings.legacyAutomaticUnits` (always written, #464) says what *Automatic* means for speed in
this project. `false`, in every project made at schema 3 or later: where the object, the project
and the app all defer, a file that recorded metres per second is shown in the region's road unit
(mph under the US and UK measurement systems, km/h elsewhere), and coaching notes are written in
the region's units. `true`, set by the migration on a project saved before schema 3: such a file
is shown in m/s, and the notes are in km/h and metres unless the app's speed unit is mph — what
those builds did. A file that recorded mph or km/h is shown in its own unit either way.

`settings.legacyKphLabel` (always written, #792): `true`, set by the migration on a project saved
before schema 11, labels speed `kph` wherever it is drawn in km/h without an attribute's display
unit — what those builds drew; `false` in every project made since, which draws `km/h`. The
stored unit is still spelled `kph` everywhere (`speedUnit`, `scaleUnit`, Settings): only the label
drawn changes.

`settings.legacyBestLapPhrase` (always written, #792): `true`, set by the migration on a project
saved before schema 11, names the session's best lap *your best lap* in coaching drawn into the
video, the sample card a Corner Callout draws without data included; `false` in every project
made since, which says *your session best*.

`settings.overlayOpacity` (0…1, default 1) fades the whole overlay layer (everything but the videos) over the picture, on top of each object's own `opacity`.

## Inputs

| Field | Meaning |
|---|---|
| `id` | UUID, referenced by display objects |
| `source.path` | file path, relative to the package or absolute |
| `kind` | `{ "video": { "_0": { "trim": {…}, "includeAudio": true } } }`, `{ "audio": {} }`, `{ "image": {} }`, or `{ "data": { "_0": { "importerID": null, "roleOverrides": {}, … , "logbookEntryID": <uuid> } } }` — `logbookEntryID` (optional, #349) is the logbook entry the file was entered as when it was added; absent before the logbook existed or with the preference off; bookkeeping that changes no render. `joinedLogbookEntryID` (optional, #841) is the logbook session the file was kept with as another logger, when the user answered that it is a second logger of a session (*This Session* or *Another Session in the Logbook*); that session's entry lists the file in its `furtherFiles`, and the input has no `logbookEntryID`, because it is not that session's laps file. Absent for every other file and every file added before #841; bookkeeping that changes no render, so it needs no schema step. `legacyFirstLap` (always written, #477): `true` on the inputs of a project saved before schema 4, whose first lap is read as those builds read it; `false` on every input added since. `legacyCornersPerLap` (always written, #585): `true` on the inputs of a project saved before schema 5, which number every corner the reference lap finds; `false` on every input added since, which number only the corners most of the session's laps agree on. `legacyCornersOnlyDropped` (always written, #598): `true` on the inputs of a project saved at schema 5, whose laps only take corners away from the reference lap; `false` on every input since, which also gain a corner most laps find and the reference lap drove through. `legacyExactDistances` (always written, #555): `true` on the inputs of a project saved at schema 6 or earlier, whose coaching says distances to the metre whatever the GPS; `false` on every input since. `legacyNoGripNotes` (always written, #558): `true` on the inputs of a project saved at schema 7 or earlier, whose coaching says nothing of grip; `false` on every input since. `legacyUnsoundSpeedShown` (always written, #780): `true` on the inputs of a project saved at schema 9 or earlier, whose objects show every speed reading, those where the GPS was unsound included; `false` on every input since, which leave them out. `legacyGapAtReferenceEnd` and `legacyMappedGUnchecked` (always written, #818): `true` on the inputs of a project saved at schema 11 or earlier, whose coaching gives the gap where the reference lap ended and reads grip and braking from the mapped G unchecked; `false` on every input since, whose gap is the difference of the two lap times and whose G is read from the GPS when the mapped G does not follow the car. `legacyGripUsedUnchecked` (always written, #828): `true` on the inputs of a project saved at schema 13 or earlier, whose Grip Used attribute reads every recorded G sample; `false` on every input since, whose Grip Used reads the GPS's G on a lap whose recorded G does not follow the car. `legacyGripTurnsAsRecorded` (always written, #830): `true` on the inputs of a project saved at schema 14 or earlier, whose Corner Callouts read grip without a car's limit with each lap's lateral G the way its logger counted a turn; `false` on every input since, which read every lap right positive. Coaching against the car's limit reads every lap right positive either way. `unsoundBridgeSeconds` (always written, #780; 3 when absent): the longest unsound stretch whose speed is bridged from the readings either side; a longer one shows no reading. Read only with `legacyUnsoundSpeedShown` false. `legacyNumberedChannels` (always written, #921): `true` on the inputs of a project saved at schema 16 or earlier, whose RaceChrono `.rcz` archive has its vehicle channels by number only; `false` on every input since, which names those the app knows. No other format reads it. `legacyFirstRecordingOnly` (always written, #1002): `true` on the inputs of a project saved at schema 20 or earlier, whose RaceChrono `.rcz` archive of a session that was resumed is read as its first recording alone; `false` on every input since, which read every recording. No other format reads it |
| `sync` | `startPositionInInput`, `offsetInProject`, `playSpeed` — `inputTime = (t − offsetInProject) × playSpeed + startPositionInInput` |

Data input settings (all optional):

| Field | Meaning |
|---|---|
| `importerID` | force an importer (`racechrono-csv`, `gpx`, …) instead of auto-detection |
| `roleOverrides` | column name → channel role identifier (`speed`, `rpm`, `canbus:Coolant`, `obd:Coolant`, `aux:Oil temp`) |
| `unitOverrides` | column name → unit text (`km/h`, `mph`, `ft`, …) |
| `attributeMappings` | this input's attribute mapping — see below. The bottom level of the chain; `roleOverrides` and `unitOverrides` are column-keyed and still win over it, so a project saved before attributes existed keeps the mapping it had |
| `deriveSpeedFromPosition`, `deriveHeadingFromPosition` | derive from GPS when the file lacks the channel |
| `resampleHertz` | resample linear channels to this rate (`null` = as recorded) |
| `smoothingSeconds` | moving-average window (0 = off) |
| `calculatedFields` | `[{ "name", "expression", "unit" }]` (see `docs/formats.md`) |
| `lapLine` | `{ "latitude", "longitude", "headingDegrees" (or null), "halfWidthMeters", "headingToleranceDegrees", "ignoreFirstCrossings" }`; when present, laps come from line crossings instead of the file |
| `runFinishLine` | a `lapLine`-shaped line: the finish of a point-to-point course (#552). With `lapLine` as the start, the file is timed in runs from one to the other. Absent in files saved before runs existed, which were all timed in laps, as an absent value still means — no migration |
| `measuresPerformance` | `true` / `false`, or absent: whether the file's standing starts and stops are measured (#553) — 0–60, the quarter mile, 60–0 — for a Stat Card. Absent is automatic: measured when the file has no laps and no runs. Nothing drew these numbers before, and a Stat Card shows them only when asked, so a file saved before renders as it did — no migration |
| `sectors` | `{ "mode": "equalDistance" / "cornerAware" / "manual", "count": 3, "lines": [ … ] }`: how each lap is split for sector times. `count` applies to the two automatic modes; `lines` holds `lapLine`-shaped gates for `manual`. Absent in files saved before sectors existed, and read as three equal sectors — safe as a decode default only because nothing in such a project draws a sector time, so measuring them cannot change how it renders |
| `circuitID` | Wikidata id (`Q112563`) of the circuit this file was recorded at, or a track-definition key for a venue the bundled list does not have. Set when the file is **added** and correctable in the inspector. Absent in older files and left `nil` on open — never worked out or applied when a saved project is opened, but for a file with `followsLogbookLaps`, or a definition saved since would change how that project renders |
| `cornerLabels` | What the circuit calls its corners, in driving order from the start/finish, one per corner the detector finds (`["1","2","3","3a","4","4a"]`). Strings, because circuits number 3, 3a, 4, 4a; a blank or missing entry leaves the map counting that corner instead. No source publishes this, so it is set by hand and kept in the track definition. **Read only while `turnNames` is empty**, and emptied when the first name is pinned |
| `turnNames` | The circuit's turn names, each pinned to its apex (#548): `[{ "label": "3a", "latitude": …, "longitude": … , "trace": [{ "latitude", "longitude" }, …] }]` — the apex, and the bend from entry to exit a point every 10 m (`trace` may be absent). A corner takes the name whose bend is within 40 m of it, so a name stays on its turn when a lap finds a corner more or fewer; a corner no name reaches is called by the named turns either side (`3a–4`) and not numbered on the map. Absent in files saved before, which leaves `cornerLabels` naming the corners as it did. The same field is kept in the circuit's `.onboardtrack` |
| `turnsSetByHand` | `true` when `turnNames` are the circuit's turns as the driver set them in **Name Turns…** (#794), by adding a turn the laps did not find or moving one: every lap is then measured at those turns and at nothing else — each placed where the lap passes within 40 m of its apex, with its entry and exit as far either side as its `trace` reaches — and a corner the lap's curvature finds is not a turn unless it is on the list. Copied from the circuit's `.onboardtrack`, which keeps the same field, when the circuit's definition is applied to a file. Absent or `false`: the corners are found on the laps and the names only name them, as in every file saved before. But for a file with `followsLogbookLaps`, which takes them again when they change, opening a project never reads the circuit's definition again, so a project saved before the circuit's turns were set keeps its own; when the circuit's `turnNames`, `turnsSetByHand` or `cornerLabels` differ from the input's, the track map's inspector offers **Use the Circuit's Turns**, an undoable edit that copies all three. No schema step is needed for this: `false` is what every earlier file meant, and nothing new is applied on open |
| `trackEdges` | The circuit's measured edges as the project copied them (#918), for a track map drawn as a road (`showRoad`): `{ "left": [ … ], "right": [ … ], … }`, the same `edges` as in the circuit's `.onboardtrack` ([tracks-and-sectors.md](tracks-and-sectors.md)). Copied when a data file is added at a circuit that has them (not a camera's own telemetry, which takes nothing of its circuit when it is added and is offered them), when another circuit or configuration is chosen, from an imported track definition that has edges, and by **Use the Circuit's Edges**. An import without edges, or choosing the circuit the file is at, leaves the copy as it is. Not drawn while the file is timed in runs (`runFinishLine`); never read from the track library when a project is opened or rendered, but by the editor for a file with `followsLogbookLaps`, so the project draws the same road on another Mac and in `onboard render`. When the library's are at other places, or are sure of other stretches, a file with `followsLogbookLaps` takes them in the editor, and for any other the inspector offers them. Absent is none, and damaged edges are read as none: the map then draws its line. Schema 18 leaves it out of every project saved before |
| `configuration` | Which of the circuit's configurations the file drove (#549): `"Club Course"`. Absent for the circuit's usual layout, which is every file added before configurations existed. It says which of the circuit's `.onboardtrack` definitions belong to the file — saved under `<circuitID>|<configuration>` beside the circuit's own, which also gain a `configuration` field — and is set when a file is added (matched from where its turns are, against each configuration's `turnNames`) or by the driver. Changing it is an edit, so never applied on open |
| `logbookMapping` | an attribute mapping table (optional, #933): the file's copy of the Logbook's mapping for the session in `logbookEntryID`, and all the input is read with. See [Following the Logbook](#following-the-logbook). Absent for an input with a chain of its own, which is every one in a project saved before schema 20 |
| `mappingDetached` | `true` when the file was relinked to another than its session's (#933): its `logbookMapping` is still all it is read with, but is the video's own, which the Logbook's does not replace. Which session the file is, is the `logbookEntryID`'s to say: it stays for another export of the same drive, is replaced for the drive of another session, and is removed for a drive the Logbook does not have or a file not found to be the same drive (#993). With neither that nor a `joinedLogbookEntryID`, the flag says the file was relinked to one that goes with no session, whether or not there is a `logbookMapping`. Absent or `false`, a file with a `logbookMapping` follows. There is no schema step for it: a file without it means what it meant, and no released build opens schema 20 without knowing it |
| `sessionTraffic` | The file's copy of the corners marked as traffic or a flag on its session in the Logbook (#937), in the form `coaching.traffic` has them; default empty. The app replaces it when they are marked otherwise there, at every opening and while the video is open, which is no step of Undo. The compile reads the copy alone, so without that Logbook — on another Mac, with `onboard render`, or once the session is removed — a video draws what it did when it was saved. Not read for a file with no `logbookEntryID`, with `mappingDetached` or with `legacyOwnTraffic`, nor while `coaching.traffic` has marks of the file |
| `legacyOwnTraffic` | `true` when the file is read with the marks in `coaching.traffic` and not its session's: set for every file of a project at schema 25 or earlier, and for one that had marks made in the video before the Logbook had its session; default `false` |
| `followsLogbookLaps` | `true` when the file is timed as its session in the Logbook is (#934): its `lapLine`, `runFinishLine`, `sectors`, `circuitID`, `configuration`, turns and `trackEdges` are then copies of what the Logbook has for the session in `logbookEntryID`. See [Following the Logbook](#following-the-logbook). `false` for a file timed in the video, which is every one in a project saved before schema 22 |
| `followsLogbookProcessing` | `true` when the file is worked on as its session in the Logbook is (#935): its `deriveSpeedFromPosition`, `deriveHeadingFromPosition`, `resampleHertz`, `smoothingSeconds` and `calculatedFields` are then copies of what is in force there for the session in `logbookEntryID`, and its positions and distance are neither resampled nor smoothed. See [Following the Logbook](#following-the-logbook). `false` for a file with settings of its own, which reach the positions too; that is every one in a project saved before schema 23 |
| `isProcessingUnanswered` | `true` for a file of a project saved before schema 23 until its driver has said whether it is to follow its session's processing (#935): the editor asks, once. See [Following the Logbook](#following-the-logbook). `false`, and when absent, for every other file: a file with settings of its own then has them by choice. It changes no render |
| `processingDetached` | `true` when a file with `followsLogbookProcessing` was relinked to another than its session's (#935): it is still read with the copy, its positions as recorded, and the Logbook's settings no longer replace it. What `mappingDetached` is for the mapping. `false` in every project saved before schema 23 |
| `followsLogbookLineUp` | `true` when the file is another logger's of the session in `joinedLogbookEntryID` and lies beside that session's own file as the two are lined up in the Logbook (#936): its `sync` is then worked out from that file's. See [Following the Logbook](#following-the-logbook). `false` for a file with a place of its own; that is every one in a project saved before schema 24 |
| `isLineUpUnanswered` | `true` for another logger's file of a project saved before schema 24 until its driver has said whether it is to follow its session's line-up (#936): the editor asks, once. See [Following the Logbook](#following-the-logbook). `false`, and when absent, for every other file. It changes no render |
| `logbookLineUp` | The copy of that line-up, in the shape of the Logbook's `lineUp`. Absent when the Logbook has not lined the file up yet |

Video input settings (all optional; older files decode as neutral):

| Field | Meaning |
|---|---|
| `trim` | `start`/`end` seconds in the file |
| `includeAudio` | whether the file's audio is used |
| `rotation` | degrees clockwise (0/90/180/270) |
| `mirror` | `{ "horizontal": bool, "vertical": bool }` |
| `crop` | `top`/`left`/`bottom`/`right` as fractions of the picture (0…0.5). A video added to play across the whole frame is given the crop that makes it fill it (#705); that is done once, on adding it, and never on opening a project |
| `color` | `brightness`, `contrast`, `saturation`, `sharpness` (1 = unchanged), `hue` degrees |
| `chromaKey` | `{ "color": "#00FF00", "tolerance": 0.3, "softness": 0.1 }` or `null` |
| `audio` | `volume` (1 = unchanged), `balance` (−1…1), `channels` (`stereo`/`mono`/`left`/`right`), `isMuted` |
| `clips` | `[{ "source": { "path": "GX020037.MP4" }, "trim": { "start": null, "end": null }, "gapBefore": 0, "speed": 1 }, …]`: files played back to back after `source` as one continuous video, each with its own trim (seconds in that file), a black gap before it and its own speed; the input's trim, sync and picture settings cover the whole sequence and each file keeps its own orientation. The M15 short form `{ "path": … }` still decodes. |
| `stabilisation` | `{ "method": "off" / "motionData" / "gyroflow" / "picture", "smoothing": 0.5, "zoom": 1.15, "gyroflowFiles": [MediaReference] }` (#262, #263). `picture` steadies from the picture's own measured movement, kept outside the project (Application Support, by file path, size and date) and measured again only when the file changes. `gyroflow` shows Gyroflow's steadied copy of each file of the video (`gyroflowFiles`: the first file, then each clip) in place of the recording's picture while all of them exist; telemetry, clocks and chapters still come from the recording. Absent `gyroflowFiles` is none.: steadies the picture from the camera's recorded orientation (GoPro `CORI`). `smoothing` is the smoothed path's time constant in seconds (0.1–3); `zoom` enlarges the picture to hide the moved edges and caps each frame's move at `(zoom − 1) / (2 · zoom)` of the picture height. Absent in files saved before it, which is `off`. Not applied to footage recorded with HyperSmooth. |
| `logbookClip` | `{ "clipID": <uuid>, "sessionID": <uuid> }` (optional, #930): the clip in the Logbook this input is, and the session it was lined up with there. See [Following the Logbook](#following-the-logbook). Absent for a clip with a `sync` of its own, which is every clip in a project saved before schema 19 |
| `lens` | `{ "mode": "none" / "fisheye" / "equirectangular", "fov": 180, "outputFov": 90, "yaw": 0, "pitch": 0, "roll": 0 }`: unwraps a fisheye (equidistant, `fov` across the picture width) or a 360° equirectangular source into a flat view. `outputFov` is the horizontal field of view of the result; `yaw` turns right, `pitch` looks up, `roll` tilts. A 360° source becomes a 16:9 picture half the source width. Applied on the GPU with a Metal kernel compiled at run time (CPU fallback when Core Image renders in software). |

### Following the Logbook

**The line-up.** Where a session sits in a clip is the Logbook's (the session's own second at the recording's first
frame); where the clip sits on the timeline, its head trim and its `playSpeed` are the project's. A
clip with a `logbookClip` keeps the two apart, and its session's data — the data inputs whose
`logbookEntryID` is the link's `sessionID` — has no line-up of its own: it goes where its clips put
it. The data input needs no field for that.

`sync` is written for every input as it always was. For one that follows the Logbook it is the
file's copy of the line-up, and it is all that a render reads: the command line, and a Mac without
that Logbook, draw what was saved. The line-up can be read back from it, so a clip can be moved
without the Logbook too: with *start* the clip's `startPositionInInput`, or its `trim.start` when
that is later,

`line-up + start − clip.offsetInProject × playSpeed = data.startPositionInInput − data.offsetInProject × playSpeed`

holds for every clip of the session, all at one speed. A clip whose Logbook clip has not been lined
up yet is the exception: it has the link and stands where it was put.

The editor writes a `logbookClip` for a clip that New Video brings from a session, for one added by hand
that the Logbook can place in the session, and when the driver chooses **Follow the Logbook's Line-Up…**.
On opening, and when the Logbook's line-up changes, it writes the new `sync` of the session's inputs, and
marks the document edited only when one of them, or a link, changed since it was saved. **Stop Following the Logbook** takes the
session's links away and leaves every `sync` as it is.

**The attribute mapping.** What a session's columns mean is the Logbook's too: a mapping of the session's
own, then its car's, then the one for all sessions (`docs/logbook.md`, *Attribute mappings*). A data input
with a `logbookMapping` follows it. The table is the file's copy of that whole chain as it is in force for the
session in `logbookEntryID`, made one, in the shape of [`attributeMappings`](#attribute-mappings) — columns,
units, signs, display units and thresholds — and it is all the input is read and shown with: not its own
`attributeMappings`, not the project's, and not the mapping in this Mac's Settings. So the command line, and a
Mac without that Logbook or with another mapping in its Settings, draw what was saved. It is kept by input, so
a video of two sessions in two cars reads each through its own car's.

- An **empty** table follows a session with nothing mapped. **Absent** is an input with a chain of its own,
  which is every one saved before schema 20, and every file that is no session of the Logbook.
- A damaged table is an error, not an absent one: read as absent it would let this Mac's Settings in.
- `roleOverrides` and `unitOverrides` win over it, as they do over any table.
- What such an input draws of *another* session of the Logbook, a personal best or a coaching reference, is
  read from the Logbook when the video is compiled, through that session's own chain. An input with a chain of
  its own reads it with no mapping, as before. The command line has no Settings of the app's, so there the
  level for all sessions is missing from another session's lap, though not from the input's own data.

The editor writes a `logbookMapping` for a data file that New Video brings from a session and for one added by hand
that is a session's own file, in both cases only while the project's own `settings.attributeMappings` is empty, and when the driver chooses **Follow the Logbook's Mapping…**, which also empties the
input's own `attributeMappings`. It replaces the copy when the mapping in force for the session is another one: as it
opens the project, before the file is read, and while it is open when the session's, its car's or all sessions'
mapping changes, or the session is given another car. It marks the document edited only when a copy changed. An input
relinked to a file with other bytes keeps its `logbookMapping` and gets `mappingDetached`: the copy, still all it is
read with, is not replaced any more and is edited in the video. Relinked to the very file of another session it takes
that session's `logbookEntryID` and follows its mapping. When the
Logbook does not have the session, or its cars cannot be read, the copy stays, and in the first case it is edited in
the video, in the Attributes window. The command line never changes it.

**The processing.** How a session's data is worked on is the Logbook's too (`docs/logbook.md`, *How a session's data is
worked on*). A data input with `followsLogbookProcessing` has a copy of what is in force for its session in the fields
that a file with settings of its own has, every level put together. What the copy does not have a word for is said by the
field: a session smoothed nowhere has `smoothingSeconds` 0. The positions and the distance stay as recorded, so its laps
are timed as the Logbook times them.

- A render reads the copy, so the command line, and a Mac without that Logbook, draw what was saved.
- When the session's, its car's or all sessions' settings have changed, or the session has another car, the editor
  replaces the copy as it does the mapping's: before the file is read as it opens the project, and while it is open. That
  is no step of Undo, and marks the document edited only when a copy changed.
- When the Logbook does not have the session, or its cars cannot be read, the copy stays.
- What such an input draws of *another* session of the Logbook is read from this Mac's Logbook when the video is
  compiled, worked on as that session is there. An input with settings of its own reads it as its file has it, as before.
- An input relinked to a file with other bytes keeps the copy and gets `processingDetached`. Relinked to the session's
  own again it follows at once where that changes nothing, and else when the driver chooses *As in the Logbook*.

The editor sets it on a data file that New Video or **Add to Current Video** brings from a session, and on one added by
hand that becomes a session or is one's own file, unless its settings were changed in the video before that; and on
another logger's file kept on a session (*Another logger's file*, below). Not on another export of a session, whose
columns the fields need not name. The
driver chooses between *As in the Logbook* and *This Video's Own* in the file's inspector, one step of Undo. The second
sets it `false` and leaves the settings as they are, and from then on they reach the positions too.

A data file with `isProcessingUnanswered` is asked about when its file is that of the session in `logbookEntryID`, by
its place or its bytes, and its settings are not those in force there. **Use the Logbook's** sets
`followsLogbookProcessing` and takes the copy; **Save to the Session** writes the settings on the session first
(`docs/logbook.md`). Another logger's file is not asked about. Either sets `isProcessingUnanswered` `false`, as does closing the question, or choosing or changing the settings in the
inspector, for every input that is the same file of the same session with the same settings. That is a record of what happened, as `exported` is: it is no step of Undo, an Undo leaves it, and it marks the
document edited. The command line asks nothing and changes nothing.

**Another logger's file.** How the loggers of a session are lined up is the Logbook's too (`docs/logbook.md`, *How another
logger is lined up*). A data input with a `joinedLogbookEntryID` and `followsLogbookLineUp` lies beside the input that is
the session's own file as `logbookLineUp` says, which is a copy of the record's `lineUp` in the same shape. Its `sync` is
worked out from that file's: the same `offsetInProject` and `playSpeed`, and a `startPositionInInput` less by the `offset`.

- A render reads the `sync` alone, so the command line, and a Mac without that Logbook, draw what was saved.
- Every edit that moves the session's own file takes it along, in the same step of Undo. When the Logbook's line-up
  changes, the editor replaces the copy and the `sync`: after it has read the project, and while it is open. That is no
  step of Undo, and marks the document edited only when something changed.
- With no `logbookLineUp` it follows and there is nothing to follow yet: it is where its `sync` puts it. The driver placing
  it then makes the place the video's own (`followsLogbookLineUp` false).
- When the session has the line-up no more, or the Logbook does not have the file, the copy stays, and the file with it.
- Without the session's own file in the video there is nothing to lie beside, and its `sync` is its own.
- An input relinked to a file with other bytes stops following and stays where it is.
- One with `isLineUpUnanswered` is asked about when it is the file the Logbook has with the session, by its place or its
  bytes, and does not lie as the line-up there says; or when the Logbook has none and its `sync` is not the one a file is
  added with. **Use the Logbook's** sets `followsLogbookLineUp` and takes the copy; **Save to the Session** writes the
  video's line-up on the session first, as `byHand`. Either sets `isLineUpUnanswered` `false`, as does closing the question,
  or placing the file elsewhere beside the first, for every half of a split file. It is a record, like
  `isProcessingUnanswered`: no step of Undo, and it marks the document edited.

It has the session's mapping and processing as the session's own file does: a `logbookMapping` and
`followsLogbookProcessing` on it are of the session in `joinedLogbookEntryID`. With one of the two, a row of the mapping
that names a column this file does not have says nothing of it, as in the Logbook: the row is for the other file.

The editor sets all three on the file of each lined-up logger that New Video brings along with a session, and on one
added by hand that is kept with a session as another logger or is found to be one, unless the driver has set that part
in the video before that. The driver chooses between *As in the Logbook* and *This Video's Own* in the file's inspector, one
step of Undo. A data file that is not kept with a session has none of this, and nor has one in a project saved before
schema 24 until its driver says so.

**The laps.** What times a session is the Logbook's as well: its file's own laps, its circuit's line or a line of
its own, the circuit's sectors, or the start and finish of its runs (`docs/tracks-and-sectors.md`). A data input
with `followsLogbookLaps` has a copy of that in the fields a file timed in the video has: `lapLine` and
`runFinishLine`, `sectors`, `circuitID`, `configuration`, the turns and the measured edges. A render reads the
copy, so the command line, and a Mac without that Logbook, draw what was saved. `onboard render` never takes the
Logbook's own for it, even where they differ by now: it does not write the project, so its video would not be the one
the project says. Only the editor replaces the copy.

- With no `lapLine` the laps are the file's own, or, where it counted none, those of the start gate it recorded, as
  the Logbook times it. A file that does not follow is not timed by its gate.
- The input keeps the `sectors` it had where the Logbook does not say how the session is split: a session in runs has
  none, and one noted without them has sector times cut another way than three equal parts, which is not known.
- A session whose timing the Logbook has not noted changes nothing, and nor does one it does not have.
- What such an input draws of *another* session of the Logbook, a personal best or a coaching reference, is read
  as the Logbook reads that session: by the timing noted with it, with the numbers its laps have there, so a lap that
  a circuit's line times can be drawn too (#994). A session whose timing is not noted is tried by its circuit's lines
  and its file's start gate. When none of them gives the laps the Logbook lists, it is read by the file's own laps, and
  a lap's number is then the file's. The lap is read when the video is compiled: a compile after that session was
  timed another way, or a lap of it left out, reads it again. For an input that does not follow it is a lap of the file's own, as before, and a session
  whose file has none gives none. Neither is a copy: the lap is read from this Mac's Logbook at every compile, by
  the command line too, with the circuits and lines saved on this Mac as the app has them. On another Mac it is that
  Mac's Logbook, and a session it does not have gives no lap.
- An input relinked to a file with other bytes stops following and keeps its copy as its own.

The editor sets `followsLogbookLaps` on a data file that New Video or **Add to Current Video** brings from a
session, and on one added by hand that becomes a session or is one's own file, unless its laps were set in the video
before that. Not on another logger's file kept on a session, nor on another export of one, whose laps are numbered by
themselves. **Use the Logbook's Laps and Sectors…** sets it on a file that has it `false`, when that is the session's
own by its bytes: with the first copy it clears the input's `legacyFirstLap`, `legacyFirstRecordingOnly`,
`legacyLapsAcrossStops`, `legacyCornersPerLap` and `legacyCornersOnlyDropped`, as the Logbook reads the file with none of them, and changes the laps named by number as
below, that of a `logbook` reference too.

The editor replaces the copy as it does that of the mapping: before the file is read, and while the project is open,
with no step of Undo, marking the document edited only when a copy changed. Where the laps are timed another way,
the laps that the video names by number (`coaching.lap`, its `lap` and `otherInput` references, both sides of
`lapComparison`, the `laps` of `export.range`) are changed with them to the laps that have the middle of the ones they
named, a whole lap only to a whole one. One that is gone becomes no lap, the session's best, or the number of the best;
a range has the laps that are left, or is `whole`. With no whole lap left there is no `lapComparison`. A file that cannot
be read then, as one that was moved, keeps its copy until it can. The lap of a `logbook` reference is the other session's own
number and is not changed.

While nothing times its session such an input has the fields the editor gave it: a line suggested from the driving, say.
They are the video's own, and are replaced when the Logbook has something. `lapLine` and `runFinishLine` of a session in
runs go the other way: they are placed in the video and written to the session when they were changed there. An Undo of
another step is no such change. For runs `sectors` and `trackEdges` are not taken: the Logbook keeps no way of splitting
them, and their course is not the circuit.

Containers macOS cannot open (MTS/M2TS, MKV, some AVI) are converted with `ffmpeg` if it is
installed (`brew install ffmpeg`, or set `ONBOARD_FFMPEG`); the converted copy lives in
`~/Library/Caches/OnboardStudio/remux` and the project keeps the original path.

Image inputs: `{ "image": { "_0": {} } }` with `source.path` pointing at a PNG/JPEG/HEIC/TIFF.

## Attribute mappings

Attributes are the app's own vocabulary for what a value means — `speed`, `brakePressureFront`,
`absActive` — and never the source's name for a channel. `canbus:…`, `obd:…` and `aux:…` carry the
logger's own name, so they are what an attribute is mapped **to**, never a key here.

The Logbook has a chain of its own for the sessions it reads (`docs/logbook.md`, *Attribute mappings*). It reaches
a data input only as the copy in its `logbookMapping` ([Following the Logbook](#following-the-logbook)), and
then stands in place of the one below.

The same table appears in three places, each deviating from the one above it: app preferences
(`attributeMappings`, JSON text), `settings.attributeMappings` on the project, and
`attributeMappings` on a data input. Each field resolves on its own, so pinning a display unit
does not also pin the source column.

```json
"attributeMappings": {
  "brakePressureFront": { "source": "brake_pressure_front", "sourceUnit": "kPa", "displayUnit": "bar" },
  "absActive": { "source": "analog_1", "threshold": 1500 }
}
```

| Field | Meaning |
|---|---|
| `source` | the file column this attribute is read from; absent = whichever column the importer matched |
| `sourceUnit` | what that column's numbers are in; absent = what the file declared. Changes how values are *read*, never how they are shown |
| `displayUnit` | what objects show it in; absent = the source unit |
| `threshold` | for a **state** attribute (ABS, traction control, pit limiter), the level it counts as on at. Such attributes have no unit to be shown in |
| `reversed` | `true` reads the column with its sign turned round, for every reader of the attribute (#817): an accelerometer axis that follows the car the other way round. `false` undoes a level above's `true`; absent = read as it is. Unlike the other fields it goes with its column: a row that names its own `source` does not inherit `reversed` from the level above |

Units are text (`kPa`, `°C`) rather than an enum, so a unit a later build understands survives
being saved by this one. A row with every field absent is dropped, so "cleared" and "never touched"
are the same document.

An absent table is automatic on every field, which is exactly what a project saved before this
existed did — so there is no migration, and such a project renders unchanged. The same holds for
`reversed`: absent reads the column as it is, which is all a build before it could do, so it needed
no schema step either.

## Display objects

Every object has `id`, `label`, `inputID`, `frame` (unit rectangle, top-left origin, 0…1 of the
output), `opacity`, `isVisible`, and a `kind`. Draw order is array order (first = bottom).

`displayUnit` (optional) pins the unit this one object draws its channel in — `"bar"`, `"°F"`,
`"ft"` — whatever the attribute's own display unit says. Absent means follow the attribute, which
is what every project saved before it existed did, so there is no migration. It reaches only the
channels the object draws a *number* for, and a unit the values cannot be converted into is
ignored rather than relabelling them. Speed keeps its own `speedUnit` on the params, because that
is what older projects carry and it spells km/h `kph` where this would spell it `km/h`.

`isLocked` (default `false`) keeps the object out of reach of the mouse and the arrow keys, and
`groupID` (optional, a UUID) names the group it moves with (#90); objects sharing a `groupID` are
one group. Both absent in files saved before them, which is what those objects were.

`followsComparedLap` (default `false`, #154) makes the object show the compared lap of the
project's `lapComparison`: a `video` object draws that lap's picture, retimed to stay level with the
lap playing, and a data object reads that lap's data at the same point round the lap. Ignored when
the project is not comparing laps; absent in files saved before, which is what those objects were.

`typeface` (optional, #118) is the font every piece of the object's text is drawn in:
`{ "family": "Futura", "face": "Condensed Medium" }`, the names Font Book shows. Absent follows
`settings.typeface`, and absent there too means each renderer's built-in fonts (Helvetica Neue for
labels, Menlo for numbers, or a text object's own `fontName`/`bold`). A font the Mac does not have
also falls back to the built-in fonts, never to a system substitute. `textScale` (optional,
default 1) multiplies the size of all of the object's text. Neither needs a migration: absent is
what every earlier project did.

| kind | params |
|---|---|
| `video` | `mirror` (`horizontal`/`vertical`, combined with the input's mirror) and `channelMask` (`red`/`green`/`blue`); the layer is aspect-fitted into `frame` |
| `speedometer`, `tachometer`, `gauge` | `GaugeParams` (the Gauge Designer): `channel`, `title`, `minValue`, `maxValue`, `speedUnit` (`mph`/`kph`/`m/s`), `unitLabel`, `majorTick`, `minorTick`, `sweep` (≤ 360), `rotation`, `counterClockwise`, `style` (`needle`/`dualNeedle`/`arc`), `secondChannel` + `secondNeedleColor`, `needle` (`length`, `tailLength`, `width`, `hubRadius`, `tapered`, `smoothingSeconds`; fractions of the radius), `ticks` (`showMajor`, `showMinor`, `showLabels`, `majorLength`, `minorLength`, `outerRadius`, `labelRadius`, `labelDecimals`, `labelScale`, `declutter`), `zones` (`[{ "from", "to" (or null = to max), "color" }]`), `zoneTargets` (`face`, `marks`, `needle`, `gradient`), `arcWidth`, `arcTrackColor`, `showFace`, `faceImageInputID` (an image input drawn as the face), `valueDivisor`, `showValue`, `decimals`, colours, `scaleAwaitsData` (always written, #487: `true` on a speedometer still on its preset 0–160 dial, which is fitted to the unit it shows when its project first has data and then set `false`; absent in a file saved before the field existed, which reads as `false` and keeps its scale), `scaleUnit` (optional, #699: `mph`/`kph`/`m/s`, the unit `minValue`, `maxValue`, the ticks and the zones are written in when the gauge shows a speed; set when the scale is fitted to a file, typed in the inspector or converted by a change of unit, and drawn converted in any other unit; absent on a gauge of anything else, on a speedometer still waiting for its file and on every gauge of a project saved before schema 9, whose numbers stand as written whatever unit is drawn). Pre-0.5 files with `redlineFrom`/`redlineColor` load as a single zone. |
| `bar` | `channel`, `label`, `minValue`, `maxValue`, `scaleUnit` (optional, #699: the unit the ends and zones are written in when the bar shows a speed, as a gauge's), `fillFromZero` (± bar: fills from zero towards the value; for `lapDelta`, `speedDelta`, steering…), `orientation` (`horizontal`/`vertical`), `fillColor`, `trackColor`, `textColor`, `zones`, `zoneColorsFill` (zone colours the fill, otherwise paints the track), `segments` (0 = continuous), `showValue`, `decimals`, `speedUnit`, `unitLabel`, `cornerRadius` |
| `graph` | `series` (`[{ "channel", "color", "lineWidth" }]`, up to 4), `axis` (`time` = `window` seconds, `distance` = `window` metres, `lap` = distance into the current lap, `channel` = each series against `xChannel` over the last `window` seconds, as a fading trail), `window`, `playheadPosition` (time and distance: where now sits across the window, 0 = left edge … 1 = right edge; new graphs 0.5), `showPlayheadLine` (a line at now, with the cursor), `xChannel`, `xMinValue`/`xMaxValue` (channel axis; null = fit the trail), `minValue`/`maxValue` (null = fit the data), `speedUnit`, `label`, `backgroundColor`, `gridColor`, `textColor`, `gridLines`, `fillUnderLine`, `showCursor`, `showLabels`, `compareBestLap` + `ghostColor` (lap axis: the best lap's trace); `ghost` (`bestLap` (default, how the graph always drew) / `coachingReference`: the lap the video compares with (`coaching`) — the fastest rolling lap, the spliced optimal lap, another file's lap — drawn from its profile, so a channel the reference does not carry has no ghost; #325) |
| `gear` | `channel` (0 = neutral, −1 = reverse, −99 = park), `label`, `showLabel`, `neutralText`, `reverseText`, `parkText`, `fontScale`, colours |
| `lapCounter` | `label`, `showTotal`, `numberOffset`, colours |
| `scripted` | `source`: JavaScript defining `background(canvas)` and/or `frame(canvas, data)`; see `docs/scripting.md` |
| `trackMap` | `lineColor`, `lineWidth`, `dotColor`, `dotRadius`, `rotation` (degrees clockwise), `backgroundColor`; `background` (`none`/`standard`/`satellite`/`hybrid`: an Apple Maps picture behind the outline. Only `none` is offered since #919; the other values are kept for files saved with them, which draw as they were saved. The picture is fetched for the session's area and kept in `~/Library/Caches/OnboardStudio/maps` until it has not been used for 30 days); `secondInputID` + `secondDotColor` (another data input drawn as a second dot, positioned through that input's own sync); `trace` (`trackOnly` (default for new objects) / `wholeSession` / `referenceLap`). `trackOnly` draws every lap but only where the car drove the circuit, leaving out the pit lane, the pit entry and exit and the paddock — which otherwise stretch the framing and squash the circuit into a corner of the object (#95). `referenceLap` draws the one lap sectors and deltas are measured against: crisper still, but it needs laps to have been detected. **The decode fallback is `wholeSession`, not the memberwise default**, because it is the record of how the app drew before `trace` existed and rewriting it would retroactively change what pre-0.21 files draw; `colorBySector` + `sectorColors` (cycled across the sectors, so a shorter list repeats; empty falls back to `lineColor`); `showSectorTicks` (a line across the track at each boundary, numbered `S2`, `S3`, … — there is no `S1` tick because the first sector begins at the start/finish line); `showCornerNumbers` (from the reference lap's curvature, not from any published map); `labelColor`, `labelScale` (fraction of the map's shorter side). The options default to off and `trace` falls back to `wholeSession`, so a project saved before them draws exactly the outline it drew before. The sectors themselves come from the data input's `sectors`. Coaching (#324, all off by default): `showReferenceLine` + `referenceLineColor` (the coaching reference's line, dashed), `colorByDelta` + `gainColor`/`lossColor` (the lap being driven painted where it gained and lost against the reference), `showBrakeMarks` (a circle at each brake point and a square at each slowest point, lap in the line colour, reference in its colour), `followCorner` (frames the corner in play from brake point to exit, the whole circuit on the straights); `showLineSpread` + `spreadColor` (#334: every other complete lap's line, faint, the quickest of them at full strength). All read the project's `coaching` reference, the best lap when none is chosen. `colorChannel` (#561: a channel's role identifier, such as `speed` or `aux:Brake pressure`; absent or `null` paints nothing) paints the lap being driven from the session's low to its high (the 2nd and 98th percentiles of the complete laps), on the ramp set in the app's Settings rather than in the file; `showChannelLegend` (default `true`) draws the channel's name and range under the circuit, which is then fitted above it. A map saved before #561 has no `colorChannel` and draws as it did. `legacyCornerLabelsOnApex` (always written, #819): `true` on every track map of a project saved before schema 13 (and of a template or style saved before format 4), whose corner numbers are centred on their apexes as those builds drew them; `false` on every map since, whose numbers stand beside the line and apart. Absent reads as `false`, but no file saved before the field is read that way: its migration sets it. `legacyCornerLabelsInTurnOrder` (always written, #862): `true` on every track map of a project saved before schema 16 (and of a template or style saved before format 5), whose corner numbers are placed in turn order as those builds placed them, so a number a neighbour pushed across another stretch of the outline stays there; `false` on every map since, whose numbers each stand by their own bend. Absent reads as `false`, and its migration sets it on every file saved before the field. `showRoad` (always written, #918; default `false`) draws the track as the tarmac between the edges in the data input's `trackEdges`, in place of the outline, wherever both sides are known beside the reference lap, gaps of up to 20 m between known places joined; elsewhere, and in the pit lane, the outline stays. A file timed in runs keeps its outline. `roadColor` is the tarmac's colour (its edges take `lineColor`, or `sectorColors`), and `roadLeastWidth` (default 6) the narrowest it is drawn, edges included, on the scale of `lineWidth`. `false` on every track map of a project saved before schema 18 and of a template or style saved before format 6 |
| `gForce` | `maxG`, `ringStep`, `trailSeconds`, `dotColor`, `gridColor`, `faceColor`, `showValues` |
| `timer` | `mode` (`currentLap`/`lastLap`/`bestLap`/`session`/`projectTime`/`timeOfDay`/`deltaToBest`/`projectedLap`), `showLapNumber`, `label`, `decimals`, `deltaReference` (`sessionBest`/`bestLap`/`previousLap`/`comparedLap`/`personalBest` — the last, #351, is the logbook's personal best at the data's circuit, read at compile; the session best when the logbook has none or it is this session) (1–3), colours, `aheadColor`/`behindColor` for the delta. `bestLap` (always written, #792; `session` when absent) is which best lap the `bestLap` mode shows: `session`, the session's quickest full lap from the first frame, or `soFar`, the quickest lap completed before each moment — set on every timer of a project saved before schema 11 and of a template or style saved before format 3. `deltaToBest` compares the lap in progress with the best completed lap at the same distance into the lap (needs a distance channel; GPS files get one automatically). `projectedLap` is the compared lap's time plus that delta. `timeOfDay` needs epoch timestamps (RaceChrono) or a recorded start time.; `deltaReference` (`sessionBest` / `bestLap` = best so far / `previousLap` / `comparedLap` = the lap comparison's other lap; files without the key use `bestLap`) |
| `textData` | `channel`, `label`, `decimals`, `speedUnit`, `unitLabel`, `alignment`, colours; formatting: `multiplier`, `offset` (shown = value × multiplier + offset), `prefix`, `thousandsSeparator`, `showPlusSign`, `minimumIntegerDigits`, `absoluteValue`, `fontScale`, `labelScale`, `fontName` (empty = monospaced; the built-in font, which the object's `typeface` replaces); `zones` (`[{ "from", "to", "color" }]`, recolour the shown value) |
| `indicator` | `channel` (empty = not bound yet; the ABS/Traction templates fill it from the data input when a channel name mentions ABS, DSC, TCS, ESC, ESP, traction or stability), `condition` (`atLeast`/`atMost`/`equal`/`notEqual`), `threshold`, `glyph` (`abs`/`traction`/`warning`/`light`/`text`), `label`, `onColor`, `offColor`, `showWhenOff`, `glow`, `holdSeconds`, `flashHertz`, `outline` |
| `statCard` | `title` (with `{detail}` keys, see `details`), `scope` (`session` / `lapAtPlayhead`), `showBestLap`, `showTopSpeed`, `showOptimalLap`, `showLapCount`, `showLaunch`, `showQuarterMile`, `showStop` (0–60, quarter mile and 60–0 from the file's performance runs, #553; `false` when absent, so a saved card is unchanged), `speedUnit`, `textColor`, `labelColor`, `backgroundColor` (#151) |
| `lapPanel` | `showBest`, `showPrevious`, `showCurrent`, `bestLabel`, `previousLabel`, `currentLabel` (headings), `showLapNumbers`, `reference` (`sessionBest` (default) / `bestLap` = best so far / `previousLap`, what the lanes compare with), `showSpeedDelta`, `showTimeDelta`, `speedDeltaRange` (± display units), `timeDeltaRange` (± s), `speedUnit`, `decimals`, `textColor`, `labelColor`, `aheadColor`, `behindColor`, `backgroundColor`, `outline` |
| `sectorPanel` | One cell per sector of the lap in progress, plus the theoretical lap. `display` (`time`/`delta`/`both`), `reference` (`bestSector` (default) = the quickest that sector was driven all session / `sessionBestLap` / `previousLap`), `showLabels` (`S1`, `S2`, …), `showTheoretical` + `theoreticalLabel`, `highlightCurrent` + `currentColor`, `holdPreviousSeconds` (seconds the lap just completed stays up after the line, 5 by default; the only moment its last sector is readable, since it finishes at the instant the car crosses), `decimals`, `textColor`, `labelColor`, `aheadColor`, `behindColor`, `backgroundColor`, `outline`. The sectors themselves come from the data input's `sectors`, not from here |
| `cornerCallout` | The coaching note for the corner in play (#323): the headline ("Turn 4: 0.31 s lost on entry"), the evidence and what to try, against the project's `coaching` reference (the session's best lap when none is chosen). `leadSeconds` (3; the card appears this long before the corner's brake point), `holdSeconds` (2; it stays this long after the corner), `showEvidence`, `showSuggestion`, `onlyOpportunities` (off: every corner gets a card, a gain reading "0.14 s gained"), `textColor`, `secondaryColor` (what to try), `aheadColor`, `behindColor`, `backgroundColor`. Blank on the straights and between laps; a template's picture shows an example card |
| `steeringWheel` | `channel` (empty = bound to the logger's steering channel when data loads), `degreesPerUnit` (1 = degrees, 57.3 = radians, the lock angle for a −1…1 channel), `invert`, `maxDegrees` (0 = no limit), `rimColor`, `edgeColor`, `rimWidth`, `markerColor`, `markerWidth`, `showSpokes`, `spokeColor`. The frame may extend past the picture so only the upper arc shows |
| `shape` | `shape` (`rectangle`/`roundedRectangle`/`ellipse`), `fillColor`, `gradientEndColor` (optional: fades from `fillColor` at the top/left to this colour at the bottom/right), `gradientHorizontal`, `strokeColor`, `strokeWidth` (fraction of output height), `cornerRadius` |
| `text` | `text` (with `{detail}` keys, see `details`), `fontScale` (fraction of object height), `fontName`, `bold`, `color`, `backgroundColor`, `alignment`, `outlineWidth`, `outlineColor` |
| `image` | `inputID` → an image input; `rotation`, `keepAspect`; data-driven: `rotationChannel` + `degreesPerUnit`, `opacityChannel` + `opacityScale`, `flashChannel` + `flashThreshold` + `flashHertz` (data comes from the first data input) |

Colours are `#RRGGBB` or `#RRGGBBAA`. Speed channels are stored in m/s and converted for display
by `speedUnit`; other channels are shown as stored.

See `Tests/Fixtures/slice.onboardproj/project.json` for a complete example, and render it with:

```sh
swift run onboard render --project Tests/Fixtures/slice.onboardproj --out slice.mp4
```

## Export settings

`export` holds the last export configuration and is what `onboard render --project` uses:

| Field | Meaning |
|---|---|
| `codec` | `h264`, `hevc` (MP4), `hevcAlpha`, `proRes4444` (QuickTime `.mov`, with alpha) |
| `width`, `height`, `frameRate`, `videoBitrate` | output size and rate; ProRes ignores the bitrate |
| `audioBitrate` (null = no audio), `audioSampleRate`, `audioChannels` | AAC audio |
| `background` | `{ "video": {} }` (normal), `{ "keyColor": { "_0": "#0000FF" } }` (overlays over a flat colour, no video) or `{ "transparent": {} }` (overlays over alpha; needs an alpha codec) |
| `spherical` | `true` tags the file as a 360° equirectangular video (Google Spherical Video V1 `uuid` box in the video track, written after encoding) so players and YouTube show a panorama; use with a full equirectangular frame and the lens unwrap off |
| `range` | `{ "whole": {} }`, `{ "span": { "start": 90, "end": 240 } }` (project seconds) or `{ "laps": { "first": 2, "last": 4 } }` (lap numbers of the first data input with laps, mapped through its sync), or `{ "eachLap": { "completeOnly": true, "slowerThanBest": 0.1 } }` for one file per lap (#150; `slowerThanBest` absent = keep every lap, 0.1 = leave out laps more than 10 % slower than the best complete lap), or `{ "eachCorner": { "onlyOpportunities": false } }` for one file per corner of the coaching lap (#326): the one in the video's `coaching`, else the lap being compared, else the first lap read; each clip from two seconds before the corner's brake point to two seconds after the corner; `onlyOpportunities` keeps the corners that lost time against the reference, biggest loss first |

Presets (`--preset` on the CLI, the Preset menu in the app): `720p`, `1080p`, `1440p`, `4k`, `vertical` (1080 × 1920),
`overlay-alpha` (transparent ProRes 4444) and `overlay-key` (blue key, H.264). The CLI also takes
`--laps first:last`, `--background video|transparent|key:#RRGGBB`, `--spherical` and `--template file.onboardtemplate`.

## Templates

A `.onboardtemplate` file is a project without its inputs: `settings`, `export`, `displayObjects`
(with `inputID` cleared), `timeline`, and `videoOrdinals` (which video input, by order, each video
object used). Applying a template keeps the project's inputs and rebinds: video objects to the
video inputs in order (extra ones are dropped), data-driven objects to the first data input. Six
templates are built in (Classic Dash, Glass Cockpit, Cockpit with Graph, Minimal, Data Wall, Social
(9:16)); user templates live in
`~/Library/Application Support/OnboardStudio/Templates/`. **File ▸ New from Template**, **Video ▸
Apply Template** and **Save as Template…** use them.

## Missing media

Inputs whose files cannot be found or read are reported per input (a warning in the sidebar, the
reason and a **Relink…** button in the inspector; a `warning:` line from the CLI) and the rest of
the project still loads and renders.

## Timeline

`timeline.segments` is a list of points in project time from which some object properties change:

```json
"timeline": { "segments": [
  { "id": "…", "start": 92.5, "label": "Chase cam",
    "overrides": { "<object id>": { "isVisible": false },
                   "<object id>": { "isVisible": true, "frame": { "x": 0, "y": 0, "width": 1, "height": 1 } } } },
  { "id": "…", "start": 130, "label": "Fade gauges",
    "overrides": { "<object id>": { "opacity": 0.4 } } }
] }
```

Each override may set `isVisible`, `frame` and/or `opacity`; anything not set is inherited from the
previous segment, and before the first segment the objects' own values apply. Camera switching and
picture-in-picture are therefore visibility and frame overrides on the video objects. Moving a
segment shifts every later segment by the same amount. Projects without `timeline` load with none.

At render time each segment becomes its own video-composition instruction, so switches land on
exact frames in both the preview and the export.

## Retimes

`retimes` (#442) are stretches that play slower or faster and moments that hold, placed in project
time like everything else on the timeline:

```json
"retimes": [
  { "id": "…", "start": 92.5, "kind": { "speed": { "end": 96.0, "rate": 0.5 } } },
  { "id": "…", "start": 101.2, "kind": { "hold": { "seconds": 1.0 } } }
]
```

`speed` plays `start..<end` at `rate` (0.1–8; 0.5 is half speed); `hold` shows the frame at `start`
for `seconds` (at most 30, and holds at one moment add up to that) before playing on. The picture and
every overlay are retimed together: an overlay is drawn at the project time the frame shows, so a
slowed gauge moves slowly and a held one stands still. The sound is muted over every retimed
stretch. A stretch that overlaps an earlier one begins where that one ends; anything outside the
project is ignored. Absent in projects saved before retimes, and absent means none — output time is
then project time, so a decode default is enough and no render changes.

## Object styles

**Video ▸ Export Object Style…** writes the selected object's `kind`, `opacity`, `width`, `height` and, when set, `typeface` and `textScale` to a
`.onboardstyle` JSON file (`{ "formatVersion": 1, "kind": …, "opacity": 1, "width": 0.22, "height": 0.38 }`).
**Import Object Style…** applies a file to the selected object (keeping its position, label and data source)
or adds a new object when nothing is selected. **Copy / Paste Object Style** (⌥⌘C / ⌥⌘V) do the same through
the clipboard. A track map's `background` is in the file, as part of `kind`, but applying a style leaves
the object's own as it is, and a new object gets `none` (#919).
