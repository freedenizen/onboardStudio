# The logbook: every track day in one place

*Milestone D (v0.32.0, GitHub milestone #12). Issues #345–#350.*

## The gap

A video remembers the data files it was made from and nothing else does. The track library
(`docs/tracks-and-sectors.md`) remembers a circuit's start/finish, sectors and corner names, so the
app knows *where* a new file was recorded — but not that the driver was there before, in which car,
what the best lap was or which file holds it. Twenty track days in three cars are twenty folders of
logger files and nothing that reads across them. Every tool people keep a season in has a session
list as its foundation: AiM's Race Studio groups a session database by date, vehicle and event;
Garmin keeps a history across days, years and cars; ApexLog, Track Evolution and Track Attack are
logbooks first and analysers second.

## The shape (#345)

`LogbookEntry` (`Sources/ProjectModel/Logbook.swift`) is one session as numbers without samples:

- **the file** — its path when added, a security-scoped bookmark that follows a move (a plain
  bookmark when the scope cannot be had), the SHA-256 of its bytes and their count, and the
  importer that read it. The hash is how the same file is never entered twice, whatever it is
  called or wherever it lives; `resolveFile()` tries the bookmark, then the path. The same
  *drive* in another file is caught by its numbers instead (#465, below);
- **its other loggers** — `furtherFiles` (#841), each a `SourceFile` like `file`: an ECU's or a
  CAN logger's file of the same drive, kept with the session because the user said so when it was
  added to a video. The session's laps, figures, grip and counts are `file`'s alone; one that is
  lined up adds the channels `file` lacks to what the windows show (#936, below). `Logbook.entry(forContentHash:)` finds a session by one of them too, so the file
  is never entered as a session of its own afterwards. The key is absent in an entry written
  before #841 and reads as `[]` — one file, which is what such an entry meant; a build before
  #841 ignores the key. Each may say how it lies against `file` (#936, below);
- **where and when** — the circuit's Wikidata id when `CircuitCatalog` recognised it, the file's
  own track name, and the date the file carries (`SessionInfo.createdAt`); `title` is the circuit,
  else the track name, else the file's name. The file's name is a title only: the *circuit* a
  session is grouped under (`LogbookFilter.circuitKey`) is the id, else the track name, else
  nothing (#455, below);
- **what** — the car (typed once, remembered per circuit by the import) and the driver (the file's,
  else typed);
- **the laps** — number, time and completeness for each, and the session's best (with its number),
  optimal (`SessionStats.optimalLap`, the best sectors spliced) and **fastest rolling lap**
  (`CoachingReference.fastestRolling`), and the top speed in m/s; and which reading the laps are
  from (`lapMeasurement`, #498, below). Each lap also keeps its sector times, `nil` for a sector
  it did not time, and its top and lowest speed in m/s (#557, `LogbookEntry+Laps.swift`). They come
  from the session's own `SectorAnalysis`, the one its optimal lap is made of. The lap the
  recording began during has none, because its first sector would start wherever the logger was
  switched on. `splitsMeasurement` says which reading they are from; an entry from before #557
  reads 0, and the Logbook reads its file for them the first time the session is shown
  (`LogbookModel.readSplits`), with no step of Undo, because they are the file's numbers and not
  an edit;
- **the GPS** — `gps`, what `GPSQuality` made of the file's positions (#555,
  `LogbookEntry+GPS.swift`): the rating's findings, the rate, dropouts, jumps, the logged
  accuracy, HDOP and satellites and the distance precision. `gpsMeasurement` says which reading it
  is from; an entry from before #555 reads 0 and is read the first time the session is shown, as
  its splits are. A file without positions keeps no `gps` but is still marked read. Since #753
  `gps` also keeps `unsoundStretches` — where the importer said the receiver had no full fix
  (`RawTable.withoutFix`, GoPro only for now) joined with `jumpMarginSeconds` (5 s) either side
  of each jump — and `distanceFromPositions`; a `gps` written before reads neither;
- **the figures read around unsound GPS** (#753, `LogbookEntry+Figures.swift`) — the top speed,
  the laps' top and lowest speeds, and a distance the builder derived from positions
  (`TelemetrySession.isDerivedFromPositions(.distance)`) are read without `unsoundStretches`, a
  derived distance as the path over the sound positions with a straight line across each stretch
  — counted only when it is no faster than the session's top speed read the same way, else
  nothing; with no speed every stretch is bridged, and steps between neighbouring sound
  positions are never judged; a distance channel the file gave is max − min as before. With no stretch the figures are
  exactly what they were. `figuresMeasurement` says which reading they are from: an entry from
  before reads 0, and one whose figures could differ (a camera's recording, positions that jumped,
  GPS never judged) is read again off the main thread when the Logbook loads
  (`LogbookModel.readFiguresAgain` → `LogbookReferences.readFiguresAgain`), with no step of
  Undo; one whose file cannot be read keeps its figures and is tried at the next launch;
- **what timed the laps** (#934, `SessionTiming`) — `lapTiming`: the file's own laps, the circuit's start/finish line,
  or a line of the session's own, with a copy of that line, the configuration it belongs to and the sectors the laps
  were split into. A copy, because the circuit's line can be moved in the track library afterwards, or go with the
  settings saved there, and the laps listed were still timed by this one. The key is absent when nothing was noted, as
  in every entry from before; one a build cannot read counts as absent. Runs have `runLines` instead. Noted when a
  file is added and followed when it is read again ("What timed a session's laps", below);
- **words** — notes and tags now; weather, track condition, temperature, tyres and setup come with
  #348, as optional keys the decoder already tolerates;
- **the videos** made from it, by path and name (#349 fills them in);
- `added` and `modified`.

Every key but `file` is optional on the way in, so an entry written by any build reads in any
other; dates are ISO 8601, like the track definitions.

`Car` is the garage: a name and notes. Cars are a list in `garage.json`, not a table — a driver
has three, not three hundred. Days and sessions name a car by its name; the garage holds one `Car`
per name, compared without regard to case (`Garage.same`). A name joins it the first time it is
typed (`Logbook.addToGarage`); `renameCar` changes it on every day and session and makes it one
with another car of the new name, and `removeCar` takes out only a car nothing names (#490).
`tidyGarage`, run as the app reads the logbook, drops a name that nothing names and that has no
notes, setups, attribute mapping or processing — what a typo leaves once it is put right — so the sidebar lists, with no sessions, only the
cars kept for what they hold.

`Logbook` is the library: one `<uuid>.onboardsession` JSON file per entry and the garage file in
`~/Library/Application Support/OnboardStudio/Logbook`, beside `Tracks` and `Templates`, read and
written through the same pattern as `TrackLibrary` (`entries()` newest session first, `save`
stamps `modified`, unreadable files are skipped rather than failing the list). Separate files, as
the tracks are, so a season can be copied, backed up, diffed or handed over as files; a selection
export and a merge-by-hash import are #350. **Local only: nothing is uploaded.** The Logbook
makes two requests, a session's weather (#560) and a circuit's aerial photo (#918), both below.

What is deliberately not here: samples (the file has them; an entry is a card, not a copy), and
anything a later build might compute differently from the same file — an entry records what the app read
when it was added, like a video does, and is re-read only when the user asks. The exceptions read it again by
themselves and leave the laps alone: a correction to a figure (#753, #828) and another attribute mapping (#931, below).

## Adding a track day (#346)

`TrackDayImport` (`Sources/MediaKit/TrackDayImport.swift`) takes files and folders: folders are walked (hidden files
and packages left alone) for every importer's extensions plus camera clips; each file is hashed first and skipped when
the logbook already has those bytes; `FormatDetector` names the importer; the session is built with default options
and the circuit identified; a file with no laps is read again with its own start gate or its circuit's line, and any
file with the circuit's sectors (`FileTiming`, "What timed a session's laps" below); the car is the batch's, else the
last session's at that circuit; the driver is the batch's, else the file's, else the last session's. Every file gets a
`Report` whose `line` is the sentence the sheet and the CLI print. File ▸ Add Files to Logbook… runs it off the main
thread behind a sheet (`TrackDayImportSheet`); `onboard logbook add` and `list` do it on the command line. Under UI
tests the app's logbook is a scratch folder (`ONBOARD_TEST_LOGBOOK_DIR`), as the templates are.

## The window (#347)

`LogbookWindow` (`Sources/OnboardStudioApp/LogbookWindow.swift`), Window ▸ Logbook, ⌃⌘L — a
`Window` scene like Attributes and Coaching, not a document: a three-column `NavigationSplitView`
whose sidebar is the scopes `LogbookFilter` computes (all, circuits by most sessions, cars, years),
whose content is a sortable `Table` (or Trends, or the Season) and whose detail is `LogbookDetail`
(#503). The table's **Session** column, the day's Clips pop-up and the detail's *Session 3 of 9*
all number a session by `LogbookEntry.sessionNumbers(in:)` over every entry, not the rows shown
(#773): computed, never stored, so a move or a removal renumbers the day at once; the column sorts
by `sessionPlace` (the day's date, the day, then the place on it). `LogbookFilter`
(`ProjectModel/LogbookFilter.swift`) does the choosing — scope and a case-insensitive any-word
search over circuit, car, driver, notes, tags and file name — so it is tested without a view.
`LogbookModel.shared` holds the entries and re-reads them after any write. **New Video**
hands the entry to the next editor through `PendingLogbookOpen`, as New from Template hands a
template; **Add to Current Video** calls the front editor's `addData(at:)`. The toolbar's Add
Track Day… and a drop of files or folders on the window run `TrackDayImport` behind the same
sheet. Fits 1024×768 (sidebar 170–280, the sessions 460 minimum — 480 before macOS 27, #803 —
a session's detail 320–420). With the toolbar's labels shown the sessions keep 630 on every macOS
(#809), and the window no longer fits that screen.

The menu bar (#450): the window publishes a `LogbookCommandContext` as a focused scene value — the
session on show, its view, whether the table has the keyboard, and the same closures the detail's
buttons and the toolbar call — and `LogbookCommands` builds the **Session** menu and the window's
items in File, Edit and View from it, so a menu item and its button cannot drift apart. Commands
that exist for two windows hold their key only while their own window is in front
(`keyboardShortcut(_:modifiers:when:)`): a dimmed menu item still takes its key and does nothing
with it, and of two items on one key a dimmed one listed first blocks the other (measured with
`NSMenu.performKeyEquivalent`). That is why the editor's menus (`EditorCommands`,
`TimelineCommands`) give up their keys with no video in front, and why ⌘⌫ removes a session only while the table has the
keyboard. The toolbar is customizable (`.toolbar(id: "logbook")` over the list, `"logbook.session"` over the session).

The window comes back where it was (#701). `LogbookPlace` (ProjectModel) is the sidebar's
choice, the view and the sessions selected; `LogbookPlaceKeeper`, in the window's background,
writes it to the preferences (`logbook.place`) as any of them changes and puts it back once the
model has read the logbook (`hasLoaded`), through `resolved(in:days:cars:)`, which lets go of
whatever is no longer there. It is the preferences rather than `@SceneStorage` because scene
storage is thrown away at a clean quit when macOS is set to close windows, which is the setting
a Mac starts with; the view was scene storage, and came back only after a crash. A place another
part of the app has already sent the window to — an import report's **Show Trends** — is not
restored over. Videos are left to AppKit's own state restoration. Under the UI tests the place
is kept in the store the panes' widths use (`UITestSupport.paneDefaults`), emptied at launch
unless `-keepPaneWidths YES`.

The detail keeps the width it was dragged to (#483). SwiftUI's `HSplitView`, where the detail
was until #503, has no autosave name and puts a pane back at its minimum width every time it
returns — after a visit to Trends, after the selection is lost and made again, at the next launch
— and the system inspector column (`.inspector`) opens at its ideal width once and at its minimum
after that; around the whole `NavigationSplitView` it also raised an AppKit update-constraints
exception when its edge was dragged. A divider of the app's own was tried and kept the width, with
a stray hairline in the detail's foot to show for it. So the split view stays as it is, and
`LogbookDetailWidthKeeper` — a zero-size view in the detail column — finds the `NSSplitView`
SwiftUI made, sets its last divider from the kept width when the column appears, and writes the
width down when
`NSSplitView.didResizeSubviewsNotification` says a divider was dragged (a window resize does not
count). The width is the preference `logbook.detailWidth`; `LogbookDetailWidth.fitted` holds it
to 320–420 and shows it narrower, without forgetting it, in a window too narrow to leave the
sessions their minimum. Under the UI tests the width is kept in a store of its own
(`UITestSupport.paneDefaults`), emptied at launch unless `-keepPaneWidths YES`, so a test neither
reads nor leaves a width in the real preferences.

## Laps read before a correction (#498)

An entry keeps the laps it was read with, so a fix to how a file's laps are read does not reach
the sessions already in the logbook: after #477 a RaceChrono session added earlier went on showing
a first lap that had swallowed the out-lap (`.rcz`) or was called partial (CSV), while the same
file opened in a video gave the corrected laps. Each entry now records which reading its laps
are from — `lapMeasurement`, always written, absent = 1; `LogbookEntry.lapMeasurement` is the
build's, and 2 is #477 — as `cornerMeasurement` does for corners (#438).

`needsLapReading` is true for an entry of an earlier reading that the correction can change: an
archive, or a file whose first lap is partial, and in both only when the laps do not begin at
lap 0. Lap 0 is the app's own count from a start/finish line, which #477 did not touch, and which
a plain re-read would not reproduce. `LapReadingOffer` shows above the table when any session in
it needs reading, and `LogbookReferences.readLapsAgain(of:through:tracks:)` reads each file with the importer
that read it first and calls `LogbookEntry.readLaps(of:)` — the laps, best, optimal, fastest
rolling lap and the best lap's corners, and nothing the driver wrote. `LogbookFigureWriter` writes them, the
one writer that is told to take the laps as well. Those it could not read keep their laps and their `lapMeasurement`, so they are offered again.

Asked for, not done at launch: it reads every such file, and it can change a best lap, which the
user should see happen rather than find. The next correction to lap reading steps
`LogbookEntry.lapMeasurement` and widens or replaces the test in `needsLapReading`.

## Attribute mappings (#931)

What each attribute is read from, in what unit and which way round, is a fact about a car's logger and now and
then about one session. A session is read through **its own mapping, then its car's, then the one for all sessions,
then what the data says**, each level filling only the fields the one above leaves automatic
(`AttributeMapping.resolved(under:)`):

| Level | Kept in |
|---|---|
| the session's | `attributeMappings` on its entry (`LogbookEntry.ownMapping`) |
| its car's | `attributeMappings` on its record in `garage.json` (`Car`) |
| all sessions | Settings, the table *All Sessions* edits in the Attributes window |

Both keys are left out when there is nothing in them, so an entry or a garage from an earlier build has no mapping
of its own and an empty table is the same as none. `LogbookMappings` is the one resolution (`inForce(for:)`), and
`Logbook.mappings()` makes it from the garage and Settings. Everything that reads a session's file goes through
`LogbookReferences.load(_:through:tracks:)`; `load(_:mapping:…)` takes a table instead, an empty one giving the file
as the data says it is. `LogbookEntry.readingSettings(mapping:)` has no default, so no reader can leave the chain
out by not knowing of it.

Before #931 the Logbook read every session with **no** mapping, the one in Settings included.

**What the chain does not reach**

- **A video's data file that does not follow it.** One that does holds a copy of the chain (`logbookMapping`, #933,
  `docs/project-format.md`): see *Videos*, below. One with no copy — in a video saved before there were any, another
  export of a session, a file added with the Logbook switched off — has a chain of its own: file, video, all
  sessions, the data (`Project.mappingResolver(for:allSessions:)`). What it draws of a Logbook session, a
  personal-best timer (`LogbookDerived`) and a coaching reference (`CoachingTracks`), is read with no mapping, as it
  always was, so no saved video renders differently. A file with a copy reads both through the session's chain, and
  again when that changes (`LogbookLapReading`).
  So Coaching and a video whose data has its own chain may differ on the same reference lap. **The two laps of one
  comparison may
  differ as well**: the Coaching window of a *video* reads the video's lap through the video's chain and a reference
  lap from the Logbook through the Logbook's, so with a mapping in only one of the two, a speed may be off by a unit
  on one side. A Coaching window opened from the Logbook reads both through the Logbook's chain, and so does `onboard
  coach <file>` when the Logbook has the file as a session (`LogbookReferences.mappingInForce(forFileAt:in:)`); a file
  it does not have, and a video's `--project`, are read as before.
- **Another logger's file in a video saved before schema 24** (`furtherFiles`, #841). The Logbook reads one that is lined
  up through the session's whole chain (#936, *What is read from another logger*, below), and so does a video whose file
  follows it; a file of an earlier video is read through its own.
- **The app's setting, from the command line.** `onboard` has preferences of its own, so it reads a session through
  the session's and the car's mapping but not through the app's one for all sessions. A session added with
  `onboard logbook add` is read again for that one when the app next opens the Logbook.

**Videos** (#933). A data file of a video follows its session's mapping when it was added from the Logbook, or by hand
and its bytes are the session's own; not another export of the drive, whose columns have other names, nor one the
driver had mapped already, nor any while something is set for that video, by the driver or a template
(`Project.newDataFollowsLogbook`): that is for every file of it. Such a
file says so in the status line (`Project.passesOverLogbook`). Relinked to a file with other bytes it stops: the copy
stays all it is read with, and `mappingDetached` says that the Logbook's does not replace it (`Input.relinkMapping`).
That is all it says: everything else, the line-up above all, goes by `logbookEntryID`, which stays, as for any
relinked file (#993). Relinked to the session's file it follows
again if the copy is the mapping in force, and else following is offered. The copy is taken in
the step that adds it (`DataEnrolments` puts it back when an Undo of something else goes to before it). It is taken
again at the start of every compile (`EditorModel.followMappings`), so before any file is read, and `LogbookFollower`
starts one when the table due for a file changes, or how a lap drawn from another session would be read
(`LoadedProject.logbookLapKeys`). While `garage.json` cannot be read (`Logbook.carsIfReadable()` is `nil`) every copy
stays, and a file added has none. It is no step of Undo, and marks the document edited only when a copy changed.
A saved video never follows by itself. **Follow the Logbook's Mapping…** is offered where the Logbook has that very
file, by its path or its bytes (`EditorModel.lookForMappingOffers`, `FileContents`), and asks first when the two are
not the same (`LogbookMappings.questionToFollow`), or when a lap drawn from another session would be read another way
(`LoadedProject.lapsReadAnew`). Keeping the video's writes the difference on the session, over its own rows for those
attributes, which cannot be done where its car sets a field that the video leaves to the data. An answer given after
the mapping changed again does nothing, and says so. The offer is not made while columns have a meaning or a
unit from an old version (`roleOverrides`), nor for a `.rcz` archive read as before its channels had names.

**The window** (#932). The Attributes window edits the three levels for the session or the car it was opened on
(`AttributeSubject`), beside those of the video in front that are its own (`Project.mappingLevels(isInLogbook:)`): none for a video whose
files all follow. A row resolves through `AttributeMappingChain`, one
type for both chains, which also says which level each value comes from. `AttributeWindowPlace` is what the window
shows of what it remembers. A renamed car is followed, window open or not, and Undo of the renaming too
(`FollowedSubject`): the change says which car became which (`LogbookChange.renaming`), since the garage alone does
not say that two were made one. When the level chosen has gone —
the session taken out or given another car, the car gone, the video closed — there is **no level** (`scope` is `nil`,
`loss` says why) until the driver chooses one: never another level in its place, which edits would then go to. A field
writes to the level it was drawn for (`AttributeLevel`) or nowhere.
`LogbookMappings.move(_:from:session:car:to:)` is a row moved up: offered only when the row it was set for reads the
same afterwards. The columns come from `AttributeSample`: the session's own file, or a car's newest session whose file
is there, read with no mapping and measured once off the main thread (`AttributeColumns`), then those only its lined-up
loggers' files have (#936, `AttributeColumns.add(_:)`), kept by session and file
for as long as the window is open (`ReadOnce`). A change of mapping meanwhile waits for the reading under way; closing
the window, or going to another file, stops it between its parts, though a file being parsed is parsed to its end.

**Changing one.** `Logbook.changeMappings(_:)` writes rows at one level or several together — a row moved from a
session to its car clears one table and writes another — or none when one cannot be written. The app's
`LogbookModel.changeMappings(_:)` makes it one step, **Change Attribute Mapping**, of an Undo the mappings have to
themselves (`LogbookMappingUndo`, `LogbookModel.mappingUndo`), which the Attributes window's Edit menu acts on. It is not
the Logbook window's: that one comes and goes with its window, which need not be open to map. With two stacks, a step
may be taken back after an edit of the other's made since, so neither writes over the other: a mapping's step
(`LogbookMappingStep`) is only the rows it changed, each written back only where it still says what the step left
(`Logbook.takeBack`), and `Logbook.apply` leaves the mappings its change did not make. The exception is a session it
takes out, by Undo of an import or Redo of a removal: what was mapped for it since goes with it. A step nothing is
left of is passed over, so Undo does something or there is nothing more to undo. A car with no record in the garage gets one. Renaming a car keeps its mapping; two spellings made one
(`renameCar`), and an imported garage's car this one knows already, keep the surviving mapping with its gaps filled
from the other's.

**The figures kept on a session** are from a mapping too. `figuresMappingKey` says which, by
`AttributeMappingTable.readingKey`: a short hash of the columns, units and signs, absent for none, which a display
unit or a threshold does not change. `TelemetrySession.mappingKey` carries it from the reading, so a session entered
from a video is known to have been read through the video's chain; one entered by a build before #931 has no key and
counts as read with none. When it is not the key of the mapping in force (`LogbookMappings.due(in:)`), whatever
changed it — an edit at any level, Undo, another car, an import, Settings — the app reads the file again after the
next reload (`LogbookModel.readForMappings`):

- the top speed, the distance, the GPS and performance runs; and with the laps their sectors and speeds, the optimal
  and rolling laps, the grip and the best lap's corners. **Never the laps' numbers and times, nor the best lap**: they
  are the file's, and videos draw them (`{pb}`).
- a session with no laps in its file is read with the line that timed it (#934, below). **When that was never noted
  and the circuit's line has moved or gone since, the laps are not found in the file again** (#981): the top speed,
  the distance and the GPS are then the new mapping's, while the laps' sectors and speeds, the optimal and rolling
  laps, the grip and the corners go on showing what the mapping before gave. `lapFiguresBehind` on the entry says so:
  which mapping they are from, and the lines the laps were last looked for with. They are read once a line is another
  one, or the mapping they are from is in force again, and not tried again at every launch before that;
- a session entered from a video has the figures the video read, through the video's chain, and is due like any other
  when the Logbook's is another: entering it does not read the file a second time while the window waits;
- one at a time off the main thread, each written as it is done, so quitting part-way leaves only the rest for the
  next launch; with no step of Undo, and without touching `modified`: nobody edited the session;
- `LogbookModel.mappingReading` counts them, `done` of `total`, a change made meanwhile joining the count, and names
  those whose file could not be read (`unread`);
- a missing file is looked for once a launch. One that is there and cannot be read is marked with the key it was tried
  with (`unreadMappingKey`) and left until another mapping is in force. Both keep the figures they have.

`LogbookMappingReader` does this. Everything the app reads from a session's file **in the background** — for a mapping,
for a correction of an earlier build's figures or laps, for turns renamed, corners and sectors a session does not have yet — is
written by one `LogbookFigureWriter`: when the file has been read, the entry is written only if the mapping in force,
the circuit's turns and lines and the entry's own figures are what they were when the reading began. Otherwise the
file is read again, so no reading replaces a newer one; what the driver edited meanwhile is kept either way.

**What is made again.** `LogbookReadings` remembers the mapping in force for every session, read into memory or not, and
gives the sessions a change reaches. For exactly those, the sessions held in memory, two cars' comparison and the laps
edges are measured from are forgotten (`MadeFromSessions`), and an open Coaching, Analysis or Replay window reads
again. Whoever is waiting for a session when its mapping changes is given it by the new one
(`LogbookReferences.readCurrent`).

## How a session's data is worked on (#935)

Smoothing, resampling, whether speed and heading are worked out from the positions, and calculated fields change what
a session *is*, for Coaching and Analysis as much as for a gauge. They are kept in the Logbook, beside the attribute
mapping and at its levels, and the Logbook reads its sessions with them. They are set in the Attributes window's
**Processing** view (below). A video follows them or has its own
(`docs/project-format.md`, *Following the Logbook*).

`DataProcessing` is what one level sets; what it leaves `nil` the next one is asked for:

| | The session's | Its car's | All sessions | Set nowhere |
|---|---|---|---|---|
| Speed from GPS, heading from GPS | yes | yes | no | on, where the file has none |
| Resampling (`resampleHertz`) | yes | yes | no | as recorded |
| Smoothing (`smoothingSeconds`) | yes | yes | no | off |
| Calculated fields | yes | yes | yes | none |
| Kept in | `processing` on its entry (`LogbookEntry.ownProcessing`) | `processing` on its record in `garage.json` (`Car`) | Settings (`Preferences.calculatedFields`) | |

- **0 is not nothing.** A rate of 0 is *as recorded* and a smoothing of 0 is *off*: a session says so over what its car
  sets. Only what is set is written, so an entry or a garage from an earlier build is one with nothing set.
- **Calculated fields have the mapping's three levels**, as a field names columns. Every level's are in force
  together. Two of one name are one channel (`aux:kph`), so the nearer level's is in force and whole: its expression
  with its unit. Names are told apart as the channels are, by case too. A level cannot take away a field of the one
  above, only give another of its name.
- **The order is worked out, not kept.** Fields are worked out one after another, so in the list in force each comes
  after all those it reads, whichever level they are of, and otherwise as listed: the level above first. Of fields that
  read each other in a ring none can have that. They stay as listed, so the first finds only what the file itself has by
  the other's name, and where that is nothing it gives no channel; what reads one of them still comes after it. A field
  that reads its own name reads the file's channel. Two cars made one, and an imported garage, are ordered the same way.
- **What a field finds to read** is what the file has before any field is worked out
  (`TelemetrySession.rolesBeforeFields`) and the fields before it in that order that have a value.
  `ProcessingChain.readings(in:)` says it for every field in force: a channel or a field that is not there, one that
  reads itself, a ring, and a field that takes the place of the file's own column of its name. The rows and the sheet
  (`CalculatedFieldCheck`) both read that. None of it keeps a field from being added, as another session's file can have
  what this one has not.
- `LogbookMappings`, which already goes to whatever reads a session, has these levels too, and `processing(for:)` is the
  one resolution. `DataInputSettings.takeProcessing(_:)` turns it into what a file is read with.
- **Changing one** is a `LogbookMappingEdit` like a row of the mapping's, in the same Undo (`LogbookMappingUndo`): one
  step, called by what changed, such as **Change Smoothing** or **Add Calculated Field**. An edit says what was there
  and what it becomes, and writes only what differs, where it is still as it was (`DataProcessing.changing(_:to:)`).
  Taking a step back does the same, so neither writes over what was set since; nor does the Logbook window's Undo. A
  field renamed is one change: when it was edited since under its new name, taking the renaming back leaves it.
- A renamed car keeps its own, two made one keep the surviving car's with its gaps filled from the other's, and an
  imported garage's fill the gaps of a car this one knows, all as for the mapping.

**What reads through it.** `SessionReading` is the mapping and the processing in force for a session, in one value, and
`LogbookMappings.reading(for:)` gives it. Every reader of the Logbook takes it whole (`LogbookReferences.load`,
`LogbookEntry.readingSettings(_:)`) and it has no default, so one that wants the file as it is says `.asInTheFile`:
Coaching, Analysis, Trends, the kept figures, performance runs, edges measured from laps, exports, and `onboard coach`
for a file the Logbook has. `onboard probe` reads the file with its own options alone. A video's file is read by the
copy in the project, which for one with `followsLogbookProcessing` is what is in force here; a lap it draws of another
session is read with that session's own (`LogbookLapReading.reading`), and for any other video with none.

**Lap times stay what they were recorded as.** Laps, runs, sectors and the rolling lap are timed on the positions and
the distance as recorded, however the session is resampled and smoothed (`SessionBuilder.Options.positionsAsRecorded`,
which `readingSettings(_:)` sets). An average over positions cuts a corner, which moved times by hundredths, and a
narrow line in a slow corner lost its laps altogether. So those three channels are never resampled or smoothed for the
Logbook: the map, the corners' places and the measured edges are the recorded ones too. A speed or heading worked out
from the positions is worked out from the recorded ones, and then resampled and smoothed itself. Where the car stood
between two runs, and when the recording began and ended, are taken from the data as recorded as well
(`TelemetrySession.recorded`). Everything made of the other channels follows the settings: speeds, corner speeds, grip,
performance runs.

**What a video hands over is timed as recorded too.** A video that follows leaves its positions as recorded, as the
Logbook does. One with settings of its own smooths its positions with the rest and is timed on
those (`TelemetrySession.positionsWorkedOn`). It writes laps to the Logbook in three places: when its file is entered
(`ProjectLogbook.enter`), and when its runs are placed, moved or put back to laps (`keepRuns` for a file with laps of
its own, `keep(runsOf:)` for one that has the Logbook's). For each, the file is first read once more off the main
thread, with all the video says of it, its line and trim too, and the positions left alone
(`LoadedProject.asRecorded(_:)`). So the Logbook has the laps the same video hands over without the smoothing. In all
three places laps that a line of the video's own timed are noted with that line (`LogbookEntry.noteTiming(by:of:tracks:)`,
and `TimedFile` for a file being added), or the Logbook would later read the file's other laps (#985). The two
that write runs refuse a session whose positions were worked on, and what was not written then is still to be at the
next compile. `TimedFile`, which times a file being added, reads it the same way. This has to be right as it is
written: the background reading for another key puts the figures right, never the numbers and times of the laps.

**Which readings are alike.** `SessionReading` has two keys, made as the mapping's was:

| | What is in it | Who compares it |
|---|---|---|
| `figuresKey` (`TelemetrySession.mappingKey`, `figuresMappingKey` on the entry) | the mapping, resampling, smoothing, speed and heading from GPS | the figures kept of a session: when it differs they are due, and are read again in the background |
| `key` (`TelemetrySession.readingKey`) | that and the calculated fields | who holds a session in memory: `LogbookReadings`, the windows, a reading still under way |

- With no processing set both are the mapping's key as it was, and with neither they are empty. A Logbook of an earlier
  build is therefore not read again on updating.
- Both keys say `positions` of a file read with a video's own settings where the Logbook, with the same settings, could
  read another session (`DataInputSettings.readsAlikeAsRecorded`): one resampled or smoothed; one with no speed worked
  out from the positions, whose runs are then not parted by a stop; and one with calculated fields, whose GPS is rated
  with them. A compile asks the same before it keeps a session whose file changed over between the two.
- No kept figure of the Logbook's own reading is made of a calculated field, so a new one makes no session due; what is
  on screen is read again.
- For the Logbook the GPS's rating is measured before the calculated fields are added; a video's is as it was. It
  finds a logger's satellites and HDOP by their names, and a field called `satellites` would have been taken for them.

**The Processing view.** `ProcessingView` shows a `ProcessingChain`, the levels as seen from the one the window edits,
made by `LogbookMappings.processingChain(editing:session:car:)`. What the rows say is worked out there, under test:

- `ProcessingSetting` is one of the four settings as a number, so that one row serves them all: its choices, their
  names, what it is when no level sets it (that of `DataInputSettings`), and how it is written. A value that is not one
  of the choices, from an imported garage, is listed beside them.
- `ProcessingChain.fields` lists the level's own fields, then those it follows. A field that is replaced is not listed:
  the one in force in its place says what it replaces.
- `CalculatedFieldCheck` is what the sheet says while a field is typed. `ExpressionFault` finds what `Expression` reads
  without complaint and can never give a value: a function or a channel that does not exist, or a function with the
  wrong number of values. A video's own fields are still checked by `Expression` alone.
- An edit is written for the level it was drawn for (`DrawnLevel`), as a mapping's row is, as one `LogbookMappingEdit`
  from what the level said to what was made of it.
- At a video's own levels the view says that whose settings a file has is chosen in the video, and its foot at the
  Logbook's levels says which videos follow (`ProcessingWording.whichVideosFollow`).

**The question of an old video.** A video that an earlier version saved has settings of its own that nobody chose over
its session's (`isProcessingUnanswered`, `docs/project-format.md`). `Project.processingQuestion(files:in:entry:)` gives the
first data file to ask about, and a bar above the preview asks (`OldVideoProcessingBar`), a file at a time.

- What is compared is the five settings, each as it would be read where no level sets it, and as its name reads: 0.3 s
  from a slider is the menu's 0.3 s. Calculated fields in another order are the same, unless one is then worked out
  before a field it reads (`partsReadOtherwise(than:)`).
- Where the settings are the same nothing is asked, also when the video smooths its positions with them. The driver
  could choose nothing but whether the map's line and the lap times move, and the inspector's menu does that and says so.
  It is asked if the two come to differ later.
- **Save to the Session** (`LogbookMappingEdit(saving:to:)`) writes all five in place of what the session set itself, off
  as off and as recorded as that, or the car's would show through. Then the video follows. The session is read as the
  video read it, but for three things: the positions, the distance and the laps timed on them are as recorded; a field
  that the car or all sessions have under another name is there too, which a session cannot take away, and the bar and
  the status line name it (`arriving`); and fields are worked out in the order they read each other, where a video goes by its list.
- Where the video would read just the same after saving as after **Use the Logbook's**, the bar offers only the latter
  (`canSave`): the difference is fields that arrive either way, or their order, and saving would only cut the session off
  from what its car is given later.
- The halves of a split file are one question (`unansweredParts(with:)`): the same file of the same session, unanswered,
  with the same settings. One answer is for all, in one step of Undo. Halves with settings of their own each are asked
  about apart, as one answer could not keep both.
- Changing one of the settings in the inspector answers it (`changeOwnProcessing(_:_:)`), also before it is due.
- The Logbook's half is one step of the mappings' Undo and the video's half one of the video's. Neither takes the other
  back.

## What timed a session's laps (#934)

`FileTiming` (`MediaKit/FileTiming.swift`) decides it when a file is added, the first of these that applies:

1. **The laps the file counted**, by markers or a lap number.
2. **The start gate the file recorded**, when the car was driven a whole lap from it. One with a finish somewhere
   else is timed in runs instead (#552).
3. **Its circuit's line, that of the configuration driven** (#983). The configuration shows in the turns, and those
   only on a lap, so the file is read with the line of every configuration and `ConfigurationMatch` asked of the laps
   each gives. The configuration found times it by its own line, or without one by the line that was crossed. Turns
   say nothing of a configuration that names none, so when they find none, such a one is taken if its line is the only
   one the car came round to and the usual layout has a line it did not. The exception is when those laps drive the
   usual layout by its turns (`ConfigurationMatch.drives`: every one it names, and those at least three quarters of
   the lap's corners): then that layout's line is off, and nothing is guessed. Otherwise the usual layout's line times
   it.

The sectors are the circuit's (its configuration's) as they are then, also for a file with laps of its own: sector
times that are split differently by session cannot be compared. **Where nobody has chosen the circuit's, a file that
recorded sector gates is split by those** (`TelemetrySession.recordedSectors`), and the note says so
(`"sectorsFrom": "file"`, `SessionTiming.hasFileSectors`). That takes a lap that comes by every one of them, and no
more of them than a circuit can have (`SectorSpec.counts`): a logger can still hold another track's. Such a session keeps them through every reading until the
circuit's are chosen (`LogbookEntry.sectorsToHave(from:)`): only then is it behind and offered the others. An entry
without that key, as every one of an earlier build is, has three equal parts there, as it did: it is not told anything
new. That three equal parts were *chosen* is `sectorsChosen` on the circuit's definition
(`docs/tracks-and-sectors.md`). An earlier build that saves such an entry drops the key: the session then counts as
split otherwise than its circuit, and is offered three equal parts. A line the car never crossed gives one lap 0,
the whole drive, and nothing is noted: it timed nothing.

**A file added to a video is timed in the same way** (`TimedFile`), and what times it is noted. That may read the file
several times, so the editor makes it off the main actor, after the compile that first reads the file and before the
file is entered (`EditorModel.timeAddedFiles`). Without one, `ProjectLogbook.enter` keeps the laps it is given and notes
nothing, except for a file with no laps and a start gate, which it reads again by the gate into three equal sectors. An
earlier build entered every file from a video so, with the video's own laps and sectors; a later reading notes what
timed those.

**Which sectors are noted.** Those of the reading, when the sector times kept are the ones it gives, lap by lap; else
none, so the video's sectors are never noted as three equal ones. The video's stay on the entry until a reading of its
figures puts three equal ones in their place, as it always did. A note holds only what the sectors go by
(`SectorSpec.cut`), so that the same cut is always noted the same.

Files added to the Logbook before this stay at three equal sectors until the driver has them timed again, by hand or
by the offer above the list (#934). Until then `SetupComparison.compare` leaves the sector times out where two sessions are
cut differently: into another number, or into as many by other gates or another mode. It goes by the note. A session
without noted sectors is taken for equal parts, as all were before, which is a guess: one from a video, cut by the
circuit's gates, is not compared with a file cut by the same ones, and is compared with one in equal parts.

What was used is noted on the entry as `lapTiming`, and **every reading of the file for the Logbook goes by the note**
(`LogbookEntry.readingSettings`, `LogbookReferences.loadTimed`), not by what the circuit has now. An entry with
nothing noted, of an earlier build or saved again by one, is read as #981 has it (below), and into three equal
sectors. When that finds the laps, the reading notes what timed them (`LogbookEntry.note(_:of:)`), in the background
writer and so with no step of Undo. A session is read only to note it when its detail is shown, once a run, for its
**Laps timed by** (`LogbookModel.lookForTiming`). `LogbookFigureWriter` writes no reading over an entry whose timing has
changed meanwhile.

**Timed another way**, in **Start/Finish and Sectors…** (`StartFinishSheet`; how the line is edited is in
`docs/tracks-and-sectors.md`) or by another configuration, the session is read again by the new timing
(`LogbookReferences.retime`, `file(_:underConfiguration:)`) and written with its laps and its note by
`LogbookFigureWriter`, which says what the entry was: that is the step of Undo, of that session alone, whatever was
read of others meanwhile. What nothing is read for, a line that gives no whole lap or a file that is not there, leaves
the entry as it was.

A circuit's line moved from the sheet times its other sessions again (`CircuitRetimer`, in
`docs/tracks-and-sectors.md`). `LogbookFigureWriter` compares the circuit's line and sectors as they are now before it
writes, so a reading by the line before does not land over one by the line after.

- `LogbookReadings` keeps what timed each session beside its mapping's key, so what was read of one timed another way,
  by the sheet or by Undo, is dropped and read again by the windows that show it. Being noted is no change
  (`LogbookEntry.isTimed(as:)`), and Undo of an older edit takes away neither a note nor laps read since for the
  circuit's line. The one exception is an edit of which laps count: the marks are of the laps there were, so its Undo
  puts back those laps with the line that timed them, and the session is offered **Time It Again**.
- The laps left out are kept by moment and stay. The lap the Coaching window was left on, and a reference lap of the
  same session, are kept by number and are forgotten.
- A window may hold an entry from before. `LogbookModel.save` therefore takes only what the driver edits from it, and
  everything read, with its note, from the entry as it is (`keepingReading(of:)`).

**A video follows the note** (#934, `docs/project-format.md`, *Following the Logbook*): `SessionLapSetup` is what a
session has for it, `nil` while nothing times the session and while the circuit's definition is there and cannot be read
(`TrackLibrary.definitionIfReadable`), as that is not a circuit with no turns. `EditorModel.followLaps` takes it before a
compile. `LogbookFollower` compiles again when it changes, or when the laps of another session that a video draws one of
do (`ListedLaps`). `LapCarry` finds the laps a video names by number again, for which its file is read both ways first:
one that cannot be read keeps the laps it had until it can. A start and a finish of runs go from the video
to the session, when they are not what the two last agreed on (`RunAgreements`). Lines that an Undo brings back from
before the video took the session's are not a change made in it (`TakenRunLines`). Runs take neither the circuit's
edges nor its sectors; added to a video, a course in runs is split by the gates its file recorded. A video that does not follow reads a
session with `loadForVideo`, as it always did.

## A session whose line was not noted (#981)

A phone's log or a clip with no laps of its own is timed by a start/finish line when it is added (above). An entry of
a build before #934 keeps the laps and not the line, so **every reading of the file for the Logbook is given the track
library**: `LogbookReferences.load(_:mapping:tracks:)` has no default for `tracks`, and only what needs no laps passes
`nil` (a session's performance runs). When the entry lists laps and the file has none
(`LogbookEntry.listsLaps(missingFrom:)`), the file is read a second time with the line.

- **Which line**: `lapLines(for:in:)`, the circuit's and then the configuration's, the first that times the laps as
  the entry has them (`timesLapsAlike`), one that leaves the same laps complete before one that does not
  (`LogbookEntry.timed(by:reading:)`). It is the circuit's that timed a file as it was added, before #983. Two lines
  close together can both pass, and the one that timed the laps gives the corners and sectors they came with. The
  start gate the file recorded is tried last, for an entry whose note such a build has dropped.
- **When neither does**, the line having moved or gone: the session comes without laps, never with others than the
  Logbook shows. Nothing that belongs to laps is then written, nor marked as read: the corners after Name Turns…,
  the grip, the laps' sectors and speeds stay as they were (`readCorners`, `readFiguresAgain`, `readWhatIsMissing`,
  `readLapsAgain`). The top speed, the distance and the GPS, which belong to none, are read. Coaching, Analysis and
  Replay say why there are no laps where they say a file could not be read, and so does the lap table when a lap
  cannot be left out (`LapsUnavailable`).
- **When the lines are others**, one saved or the session given another configuration, what was given up is taken up
  again: a session held in memory without its laps and the windows that show it, the corners and figures not read,
  the laps edges are measured from. `LapLinesTried` remembers the lines each was looked for with, so nothing is
  read again while they are the same; and whoever asks for a session held in memory with its laps is given it
  without a definition being looked up. A line saved
  while the file is being read has it read again before anybody is given it (`readCurrent`). Edges that could not
  be measured are noted with the sessions they were tried without, and what each was read with: the lines, the mapping and the
  file by its size and date, or that it was away (`EdgeNote.missing`). They are tried again when that is another, and
  not at each launch (#992).
- **Videos are left as they were.** One read against a lap of such a session, or against it as the personal best,
  has never had its laps and draws without them (`loadForVideo`, `LogbookDerived.make`): with them, a saved video
  would change. That goes for one whose data follows the Logbook's mapping too: it has the session's mapping and
  not the line. So the question whether to follow, which names the sessions whose laps would be read anew
  (`LoadedProject.lapsReadAnew`), does not name such a session: no mapping gives a video its laps. A data file that
  follows the Logbook's *laps* (`followsLogbookLaps`, schema 22, #934) is the exception: it is read against the laps
  the Logbook lists, the line's too (#994, `LogbookLap`). One that follows how its session is *worked on*
  (`followsLogbookProcessing`, schema 23, #935) has the other's smoothing and fields too, and not the line for it.

## Conditions and notes (#348)

`SessionConditions` (`ProjectModel/SessionConditions.swift`) — weather and track from short
lists, the air temperature in °C (always: `TemperatureDisplayUnit` is only how it is read and
typed, Settings ▸ Units, #651), tyres and setup as text — sits on the entry as `conditions`,
beside `notes`; every part optional and the decoder forgiving of words a later build adds (an
unknown weather reads as not noted rather than failing the entry). `ConditionsEditor` in the
window's detail writes straight to the entry: pickers and the temperature as set, text fields on
Return or losing focus, never per keystroke. `summary` is the table's column and the sheet's
future "what the day was like". These are library files, not a document, so the edits are not
undoable, as the track definitions' are not.

**The weather, looked up (#560).** `WeatherLookup` (`ProjectModel/WeatherLookup.swift`) is the
arithmetic: a `Request` rounds the place to a tenth of a degree and spans the session from six hours
before (for rain that left the surface damp); its `url` is Open-Meteo's archive, or its forecast
record for a session under six days old, which the archive has not reached, asking for hourly
temperature, precipitation and cloud cover in Unix time, GMT. `reading` takes the air at the
middle of the session between the hours either side, the sky from the hours that overlap it (rain
of 0.1 mm or more in every one is *rain*, in some *mixed*, else mean cloud under 30 % *sunny*, under
70 % *cloudy*, else *overcast*), and the surface (0.5 mm over the session *wet*; any wet hour, or
0.2 mm in the six hours before, *damp*; else *dry*). `SessionConditions.fill` writes only the empty
fields and adds them to `lookedUp`; `keepingLookups` takes a field off it when the driver changes
it, which `ConditionsEditor` applies on every save. The place is the catalogue circuit's, else the
course's first point, else the file's first fix. `LogbookModel.lookUpNewWeather` runs after every
reload on entries added since `Preferences.weatherSince` (set the first time a build with the
lookup runs, so the logbook from before is offered, not looked up unasked) that have no
`weatherLookedUp`, when `lookUpWeather` is on: bookkeeping, as the import was, so no step of Undo. A
failed request is not stamped and is tried again next launch. `fillWeather` (the offer, and Fill In
Weather on a selection) looks every session up first and then writes them in one `edit`, one step
of Undo. `WeatherService` makes the request; under UI tests it answers itself (sunny, dry, 21.5 °C).

**A circuit's aerial photo (#918, #942).** `AerialPhotoSource` (`ProjectModel/AerialPhotoSource.swift`) is who
may be asked: `all`, in order of preference, each with its country and box, how it is asked, its largest
picture and the credit its licence wants. `covering(_:)` picks by the circuit's country and place; a circuit of no
known country is asked of the USGS alone, when it is in its box (`Scripts/update-circuits.sh` gives a country to those
Wikidata has none for). Germany is a service for each state, whose boxes overlap: the
circuit's are asked in turn, the one it is nearest the middle of first (tried on the catalogue's 61 German
circuits: 74 questions for the 55 found). An `id` is what the records on people's Macs say, so it never changes. To
add a source, read its capabilities and its licence, look at a picture (Croatia's has a watermark across the
ground; Italy's AGEA answers `exportImage` with a chequerboard, and its licence is for the files one downloads), and add its row to the user guide's list: nothing may be sent to a host that is not there, and
`AerialPhotoRequest` (MediaKit) follows no redirection to another. The tests hold the guide's list and `all` to
the same hosts. `AerialPhotoLookup` is the
arithmetic. `driven(in:)` is the space a session's
complete laps took, less a thousandth of the positions at each side; `box(for:at:)` pads it by 150 m,
moves it out to 0.001° and is `nil`, so that nothing is sent, when the box is where no source has photos,
wider than 15 km, or more than 10 km from the circuit it is filed under. `pixelSize` keeps
degrees per pixel equal both ways, since an image server does and would otherwise widen the box: 0.6 m to a
pixel, or coarser where a side would pass 4,000.
An image server (the USGS) gets two requests that carry the box and nothing else:
`exportImage`, whose answer says where the picture is and which extent it really has, and `query`, for the
newest `Year` of its category 1 items. A picture is fetched only from the host that was asked. A WMS gets
`GetMap` in degrees, west first, which is `EPSG:4326` in 1.1.1 and `CRS:84` in 1.3.0, and answers with the picture;
`pieces(of:from:)` divides one larger than the service gives, and `PictureParts` joins them, so that the whole
covers the box to the pixel. An ArcGIS map (`.mapServer`: Wallonia, New Brunswick) gets `export` with `f=image`, in
degrees like the rest and in the same pieces: no ArcGIS service tried refuses degrees, so none is asked in Web
Mercator.
Tiles (`.tiles`: Austria, Japan, Denmark, Finland, New Zealand) are the one kind that only comes in Web Mercator. `AerialPhotoTileGrid` picks the
zoom whose pixels on the ground, at that latitude, are nearest in size to the picture's own (0.6 m, coarser for a large
circuit), within the zooms the service has, and lists the tiles the box touches, 676 at the most.
The fetcher asks for four tiles at a time. A 404 is ground with no photo, left white
(and of MapTiler a 204, by `AerialPhotoTiles.missing`; of any other service that is no answer); a tile that fails in any
other way (no answer, a 429, a 5xx, not a tile) is asked for once more after the pause, and then fails the source.
Where so many are missing that the rest are no photo, one zoom coarser is asked, and one more, before the place has
none: a service need not go as far in everywhere. Tiles whose pixels are more than about 1.4 times the size of the usual
picture's make a smaller picture, with a pixel for each of theirs; any finer than that are spread over a picture of
the usual size. `TilePicture`
looks up every row of the ordinary picture where its latitude lies in the tiles, so what is kept covers exactly
the box, with equal degrees to a pixel, and nothing after it knows it was tiles. Rows spaced evenly
instead would be up to two pixels out at 60° north. Neither publisher's terms say how fast tiles may be asked for
(basemap.at: any use, credited and linked; GSI: tiles read as they are needed want the credit alone).
`AerialPhotoFetcher` (MediaKit) does it over a `load` it is given and tries a 5xx once more. What a
service has no photo of is transparent from an image server and white from the others, asked for JPEG (253, not
255, from an ArcGIS map). Estonia's draws an error in small print on white when a picture is too large, so it is asked
for no more than 2,000 pixels. A
picture less than a twentieth there from the first, or less than half from the second, is none: a state's service
shows its own side of a border. One 95 % there ends the asking; else the source that shows most is kept.
A record of no photo names each source that had none and when
(`source` and `fetched`, `othersWithNone`), so each holds for its own 30 days and one a later build adds is
asked at once. Sources that failed are in `unanswered`, by id with when: beside no photo they are asked at the next
launch and are never said to have none; beside a photo of a part of the place they are asked for the same box a day
later (`AerialPhotoPlan.sourcesForTheRest`), and a picture that shows more takes its place. Laps that ran out of a
photo whose own source fails do not get a neighbour's part instead. Where every source failed nothing is written.
`AerialPhotoStore` keeps
`~/Library/Application Support/OnboardStudio/Aerial/<circuit>.json` (the box asked for, the extent, size,
source, year, when) beside the picture, as it was sent or as joined. It is Application Support and not Caches because
Replay draws it offline. A new picture
has a new name and the record is written after it, so the two always belong together. Configurations share
the circuit's photo; when laps run more than 50 m beyond the laps it was fetched for, the box is widened to
both.
`AerialPhotoPlan.due` says which circuits to ask about after a reload: those the catalogue knows, of
sessions added since `Preferences.aerialSince`, where a source may have one, that have no photo, or one the new sessions
(`sessionsThrough`) have not been held against. Nothing in an entry says where its laps went, so a file is read
again, off the main thread. A `Due` has every session of each configuration, those with a complete lap first and then
the newest first, and `AerialPhotoPlan.laps` reads on only from one that cannot say where it was driven, so one file a
configuration is the usual cost (#965). An entry does say when its file has no positions
(`LogbookEntry.isWithoutPositions`: its GPS was judged and there was none): such a file is never read for this, and
makes no circuit due, or it would again at every launch. `NoLaps` says why nothing was found, and has the words for
it: files that could not be read, sessions with no position, or both. `AerialPhotos` (app) is the one
place that asks, for the Logbook, the card and Replay. A circuit is `underWay` from before its laps are read
until its answer is in, so a place is never asked about twice at once, and finding it so is no failure: the
card says nothing of it and the Logbook looks again at its next reload. A request nobody pressed a button for
that fails is silent, and nothing asks about that circuit by itself again until the next launch; one whose
sessions could not be read, or were not driven there, is `passedOver` for as long, by the Logbook alone,
since Replay has laps of its own. Replay names no session when it asks, so a new photo that takes in all
that the one before was asked for keeps its `sessionsThrough`. `AerialPhotoRequest` makes the request in
a session without cookies or cache, and waits through 90 s of silence, not 90 s in all: some services draw a large
picture for 18 s before they send any. Under UI tests `AerialPhotoService` (app) answers with the fixture's invented
picture, whose
road runs under the laps of the fixture session at a circuit (`Scripts/make-aerial-fixture.py`). There is
no way to take a photo away yet.

**Keys for photos (#942).** A source whose `key` is not `nil` (`AerialPhotoSource.keyed`: Denmark, Finland, New
Zealand) is asked only with a key of the driver's own. `KeyNeed` says where in a request its publisher takes it (a
header for LINZ, HTTP Basic for the National Land Survey of Finland, the address alone for Datafordeleren), where one
is got, what is asked for to check one, and which answers are refusals: 401, 403, and LINZ's 400 with *API Key
Invalid* in it. **Check Key** believes a 200 only when it is what was asked for, a picture or LINZ's list of tiles.
The key is an `AerialPhotoKey`, which prints as "a key". `KeychainAerialPhotoKeyStore`
keeps it, under the service `com.onboardstudio.aerial-photos` with the source's `id` as the account; its tests have a
keychain of their own and never open the Mac's. `AerialPhotoRequest.request(to:of:with:)` is the one place a key
goes into a request, and makes none for an address that is not the source's own scheme, host and port;
no redirection is followed elsewhere, and an error loses the address it carries before anybody can log it. No answer
is taken from a cache: with a key in a header the address is the same for each, and LINZ lets its tiles be kept a week.
`AerialPhotoFetcher.KeyRefused` is thrown when there was no photo and a source refused its key: that source
is written down neither as having none nor as silent. Beside a photo of a part of the place, the sources that were
refused or had no key are in the record's `wantingKey`, and are asked for the rest once there is a key that works.
`AerialPhotoKeys` (MediaKit, so that its tests are of what the app runs) knows which keys there are and how each
stands, and never holds one: it reads them away from the main thread for a check or a photo. A key that was
refused, or that the keychain did not give, is a block: its source is asked by hand alone until the key changes, is
found to work or the app quits, whatever **Check Key** said in between, and when it ends the logbook's circuits are gone
through again. One that is gone from the keychain is no longer entered. `AerialPhotoPlan.Keys` carries all this to who is
asked (`askable`), what the card and Track Edges… say, and `keyWanted`, their button. Under UI tests the keys are in memory, one with "refused" in it is refused, and any other
gets tiles of plain green.
Denmark's photos are Datafordeleren's and not Dataforsyningen's, the same agency's other service: that one's
`orto_foraar` is the photos of 2004 to 2011, and a person's own key there lasts 14 days. Finland's free service ends at zoom 16;
its finer coverage service answers in GeoTIFF, a kind of service nothing here asks yet. None of the three has been
asked for a picture with a real key while this was built.

**Satellite pictures to measure on (#942).** `AerialPhotoSource.measuring` is Mapbox and MapTiler: sources with
`measuringOnly` set, worldwide, whose picture may not be kept and whose edges may not be handed on. They are not in `all`,
so nothing that fetches a photo to keep, lays one under Replay or names who has one comes to them;
`AerialPhotoFetcher.fetch` leaves them out and `AerialPhotoStore.save` refuses them whoever asks. `AerialPhotoPlan+Measuring`
says when they may be asked: with no photo, and every source that covers the circuit, keyed ones too, having said within 30 days that it
has none. One that did not answer may have one, so it stands in the way. Mapbox's terms allow requests only in
answer to a person, so there is no fetching by itself, and `EdgeMeasurementPlan.due` never names such a circuit: the one
caller is **Get Satellite Picture** in Track Edges…, through `LogbookModel.measuringPicture` and
`AerialPhotoKeys.measuringPicture`. The `AerialPhoto` that comes back is held by the sheet's state and by nothing else,
and the sheet's window is kept out of the pictures macOS takes of windows to show at the next launch (`NoWindowSnapshot`).
`MeasuringPictureOnDiskTests` fetches one by `AerialPhotoKeys` and the system's own loading, with stand-ins for the sheet
and what it does with a picture, and then looks for it in every file written meanwhile. The box is that of the laps of the
session open in the sheet and of one session of every other configuration (`AerialPhotoPlan.sessionsToMeasure`): where
the newest was driven somewhere else the next is read, as nobody widens a picture that is not kept. What is measured is kept as if by itself (`keepMeasured`), an `EdgeNote` with no `picture` when it could not be.

`AerialPhotoAsker` asks for both kinds; it has no folder. A source with `measuringOnly` is sent at most
`mostRequests`, counted there, whatever is lost on the way and asked for again. Both take the key in the address alone.
`KeyNeed.isSpent` tells an account that has had its share (429, 402, or a 403 that says *quota*, *exceeded* or
*suspended*) from a refused key; neither company documents what it answers then. Their documents do not agree on the size of a tile, so
`AerialPhotoTiles.sides` has 512 first and 256 second, and the first tile that comes decides how far in to go.
`TrackEdges.measuringCompany` knows their edges by the company's name in `source.detail`: `TrackLibrary.forSharing` leaves
those out, `TrackEdgeEditor` adds the name when others are put right over such a picture, and `TrackLibraryBundleTests`
refuses a shipped file with any. Both companies want their logo on the picture as well as the words: `SatelliteLogo` shows
the one `MeasuringOnly.logo` names, a file of `App/Logos` left as it came, in the corner the captions leave free. They are not in the asset catalog, which
rounds a size to whole points and so stretched Mapbox's by 4 %. Under UI tests a picture is the fixture's
road moved to Kirkistown, and a key with "spent" in it is of an account that has had its share. Neither company has been asked for a
picture with a real key while this was built.

**A circuit's edges (#918).** Where a configuration has a photo and a timed session and no edges,
`LogbookModel.measureNewEdges` measures them with no step of Undo; [replay.md](replay.md) says how, when and
when not. The card's line is `CircuitEdgesLine`. **Track Edges…** (`TrackEdgesSheet`) is on the card and in the
Session menu for a circuit of the catalogue with a lap there to show the edges along; Done is one step, **Edit Track Edges**, which restores the edges alone, and the note of whether
they were removed. **Undo Name Turns** leaves edges and a plan kept since as they are.

**The setup sheet (#559).** `SetupSheet` (`ProjectModel/SetupSheet.swift`) sits on the conditions
as `sheet`, beside the free-text `tyres` (the tyre set) and `setup` (what was changed, shown as
*Changes*): pressures at each corner cold, hot and bled in kPa, camber in degrees, toe per axle in
its own `toeUnit` (mm, in or °, none converting to another without the wheel's size), ride height
in mm, bump and rebound clicks, bars and wing as words, and `name`, the saved setup it was loaded
from. Pressures typed in psi or bar are kept to a tenth of a kPa, so the same pressure typed twice
is the same value. A conditions block with no sheet is written without the key, as an earlier build
wrote it. `SetupItem` lists every value with its title, text and comparison key — what Trends
splits sessions by. Saved setups live on the garage's `Car` (`setups`, `startingSetupID`);
`Logbook.applyStartingSetup` puts the starting one on a new session that notes no tyres and no
setup, at import (`TrackDayImport`), on entering a video's session (`ProjectLogbook.enter`) and on
**Set Car** for an import's days. A car with setups is not tidied out of the garage, and a rename
that makes two cars one keeps both cars' setups. The pressure unit is
`Preferences.setupPressureUnit` (empty follows the speed: psi with mph, else bar).

## Videos and the logbook (#349)

`ProjectLogbook` (`MediaKit/ProjectLogbook.swift`) and `EditorModel+Logbook.swift`. A data file
the user has just added is entered after its first compile — the same moment the track definition
and the details are applied, and under the same rule: only for a file just added, never on
opening a saved video. The entry is found by the file's bytes or made, the input keeps its
`logbookEntryID` as bookkeeping written without an undo step of its own (an undo of Add Data
takes the whole input away anyway), and blank car and driver details are filled from the entry.
Inputs wait in `pendingLogbook` in the order they were added, so a video's first file is entered
before a file kept with its session.
`Preferences.logbookAutoAdd` (Settings ▸ Logbook) turns it off. A video with a place on disk is
recorded on its entries' `projects` after each compile and when it is saved
(`EditorModel.recordProjectInLogbook`, which asks the document where it is now: the editor's own
`fileURL` is where the window was opened from, and stays `nil` for a video saved since). Until
#667 it was recorded only as a data file was entered, so a video made from a session — new, with
no place yet — was listed on no session however it was saved afterwards.

It is taken off an entry again (#1096) when neither the video as it is open nor its file as last saved has data of that
session (`ProjectLogbook.entries(listing:without:logbook:)`), its own file or another logger's. A video closed without
saving is thus where it was. In doubt a video stays listed: when its file cannot be read, its drive unplugged, and when
it has a data file that does not say whose it is, as one saved before the Logbook had said. It is looked at after a
compile, when the video's sessions, its place or its file is another than last time, and when its window closes, by what
is saved alone, unless another window has the same file. AppKit closes a window only once what was to be saved is, and
puts the new file in the old one's place when it is whole. ⌘S by itself compiles nothing, so the old entry lists the
video until the next compile or until it is closed; and the app may quit before it has looked, which the next opening of
the video puts right. Like the adding, it is no step of Undo in the Logbook. A video never saved has no path,
and is on no list.

Every finished export
(the sheet, the vertical video, the debrief) goes on `exports`. Relinking runs once per load: an input whose file is
missing takes the entry's bookmark's place as an undoable *Relink Data File*; an entry whose path
is stale while the video's is good learns the new one.

## Whose a data file is (#841)

Entering every data file added to a video counted a second logger's file — the ECU's beside the
GPS logger's — as a second session of the same drive, in the car's totals, laps and grip, and filed
it under the car of the circuit's last session, unseen. Now only the video's first data file is
entered without a question. A later one (or the second of several added at once) that the Logbook
does not know — not its bytes as a session's file or another logger's, not the same drive from
another export — is read first (`ProjectLogbook.read`: hash, lookup, samples with default settings,
the #465 check) off the main thread, and `WhoseFileSheet` asks about every such file in one sheet:
*This Session*, *New Session*, *Another Session in the Logbook* or *Don't Add*, with Cancel for
none. `WhoseFile.proposal` proposes *This Session* when the file's clock (`ProjectLogbook.clock`:
its first and last samples' epochs, else its recorded start and length) overlaps the video's
first file's, *New Session* when it does not or either has no clock; `WhoseFile.sessions(near:)`
orders *Another Session*'s list, that day's first. Nothing is added before the answer, so Cancel
leaves nothing to undo.

`ProjectLogbook.file(_:as:thisSession:into:)` files each answered input after its first compile:
*New Session* through `enter` with the car the row showed (`Request.carIsChosen`, so a blank car is
none rather than the circuit's last); *This Session* (the entry of the video's first data file:
its `logbookEntryID`, else the one with its bytes) or a chosen session through
`Logbook.addFurtherFile`, the input remembering the session as `joinedLogbookEntryID`, not
`logbookEntryID` — Coaching, Analysis, Replay and grip read that as "this input is the session's
laps file". A file the Logbook knows by its bytes is found, whatever the answer, as what it is
there: a session's own file as that session (`logbookEntryID`), another logger as one again
(`joinedLogbookEntryID`) — so the ECU file added to another video, or as a video's first file,
is never taken for the session's laps file — and the status line says it is already in the
logbook. *This Session* is decided by one rule, for the sheet and for the filing:
`ProjectLogbook.sessionOfFirstFile` (the entry the first data input remembers while the Logbook has
it, else the one it was kept with, else the one its bytes are in). The sheet offers it only when
that finds a session, or when the first file is about to be entered — added just before and still
loading, or the first of the files added at once — and can be read (`willBeASession`); inputs are
filed in the order they were added, so it exists by the time the others join it. Each answered
file is one step of the Logbook window's Undo (`LogbookModel.windowUndo`, named *Add ecu.csv to
Session* or *Add Session*) when that window has been open; an unasked one is bookkeeping, as
before. Relinking follows a moved logger as it follows a session's file
(`ProjectLogbook.relinkedFurtherURL`, `relinkFurtherFile`: the record of that path, else of that
name, else of those bytes). The session's detail lists its other loggers (`SessionOtherLoggers`),
and **Remove from Session** is a Logbook edit named by `LogbookEditName.of` (*Remove ecu.csv from
Session*). Tests: `WhoseFileTests`, `LogbookFurtherFilesTests`, `WhoseFileUITests` (J84).

### How another logger is lined up (#936)

The two clocks of a session's loggers seldom agree. How they lie against each other is the session's fact, kept on the
record of the other file: `SourceFile.lineUp`, a `LoggerLineUp` of the seconds to add to a time in that file to reach
the same moment in the session's own (`offset`, the sign of `DataAlignment.Result.offset`), and how it was reached:

```json
"lineUp" : { "offset" : 17.5, "origin" : "match", "role" : "rpm", "score" : 0.98 }
"lineUp" : { "offset" : -3.25, "origin" : "byHand" }
```

A file without one is not lined up, which is every file kept before #936 and one whose line-up this build cannot
read. A build before #936 leaves the key out of a session it saves. A match becomes a line-up only when it is
convincing (`LoggerLineUp.init?(_:)`, by `DataAlignment.Result.isConfident`, #842). It belongs to the file's bytes
(`contentHash`): a file that moves keeps it, and it goes with the session to another Logbook.

It is changed by `Logbook.lineUpFurtherFile(contentHash:of:as:)` alone. A window hands back a session whole, perhaps
from before a logger was lined up, so what it saves takes the line-ups from the session as it is
(`LogbookEntry.keepingLineUps(of:)`, in `ConfigurationChoices.take`). `Logbook.apply` does the same for Undo: a step
changes the line-up it made, where that is still there, and leaves one made since. The change it returns has the
line-ups it found, so a logger added in one step and lined up after it comes back lined up with Redo.

**What sets it.** A file is lined up by itself once, as it is added: with **Add Logger File…** on the session
(`LogbookModel.addLogger`, `ProjectLogbook.loggerToAdd`; one step of Undo with the file), or from a video's question
whose it is (`LogbookModel.lineUpLogger`, a step of its own, as the file is on the session by then). Files kept before
are not touched: the driver lines them up with **Line Up with…** on the row. Both files are read as the session is
(`SessionReading`) and compared by `LoggerMatching`:

- *By a channel the driver chose* a match counts as it does in a video, by `DataAlignment.Result.isConfident`.
- *Unasked* it is held to more (`DataAlignment.UnaskedTest`), because the file may be of another session at the same
  circuit, whose laps read much alike. The correlation has to be 0.97 or better, over at least half of the shorter
  recording: two recordings of one drive agree better than that, and two sessions of one day do not, though some of
  them pass `isConfident`. Only the most telling channel both have is tried, and only one of
  `DataAlignment.preferredRoles`: where the revs disagree, a throttle that agrees is no reason not to ask.
- A channel the session has from another lined-up logger is not offered: files are lined up with the session's own.

**By hand.** **Line Up by Hand…**, in the same menus, opens `LoggerByHandSheet` on `LoggerByHand` (MediaKit): an offset,
typed or nudged, and a channel of `LoggerMatching.roles` from each file. It opens on the line-up there is, else with
the two files beginning together, and an offset not changed keeps the line-up as it was reached; any other is
`.byHand`. A `ChannelTrace` is what is drawn of a channel: every reading when there are few, else the lowest and the
highest of each column, so that no peak is lost. Each is scaled to its own file's range, as the two may be of another
scale. How well they match where the file lies is `DataAlignment.agreement`, said in words too, which is what VoiceOver
reads of the graph. An offset with none of the file within the session is refused (`isWithinSession`).

A try that changed nothing is not kept; its reason is on the row until the app is quit (`SessionLoggers.failed`,
`LoggerMatching.Outcome.reason`). The menu's channels are found when the session's detail is on show, after a moment, so
that going through the table does not read every session's files.

**Videos.** A video that has the session's own file and the other logger's lays the second beside the first by the same
`LoggerLineUp`, of which it keeps a copy (`DataInputSettings.followsLogbookLineUp`, `Project.followLoggers`). **New Video**
brings the lined-up files along (`EditorModel.addSessionLoggers`). A change of the line-up, by any of the ways above or by
Undo, reaches an open video at once (`EditorModel.loggersDue`) and a closed one when it is next opened. **Clear Line-Up**
moves nothing there: the file stays where it last was, and its inspector says so. A video can have a line-up of its own,
which nothing here touches. What is in the file is in `docs/project-format.md`, *Another logger's file*.

**The question of an old video.** A video that an earlier version saved lined the file up itself, and nobody chose that over
the session's (`isLineUpUnanswered`). `Project.lineUpQuestion(files:record:span:)` gives the first file to ask about, and the
bar of the processing's question asks (`OldVideoLineUpBar`), after that one.

- What is compared is the offset (`Project.lineUpHere`), to the hundredth of a second that is said. Where it is the same
  nothing is asked, and is once the two come to differ.
- With no line-up in the Logbook there is only the video's to give. A file whose `sync` is the one it was added with was
  lined up by nobody, and is not asked about.
- **Save to the Session** writes the offset as `.byHand` (`LogbookModel.takeLineUp`). It is refused, as in the sheet, when
  none of the file falls within the session, and there is no one offset between two files that play at different speeds
  (`LineUpQuestion.own` is then `nil`, and the button is not there).
- That is a step of the Logbook window's Undo. When that window is not open it waits for it
  (`SessionLoggers.waitingForUndo`), and then takes back the line-up alone, and only while it is still the one that was
  saved, as other edits may lie between.
- The mapping and the processing of the file are not asked about, and stay the video's own.

Tests: `LineUpQuestionTests` (of the model and of the app), `LineUpQuestionUITests` (J107), `VideoLoggerFollowingTests`, `LoggerFollowingTests`, `Schema23ProjectTests`, `VideoLoggersUITests` (J106),
`LoggerMatchingTests`, `UnaskedAlignmentTests`, `SessionLoggersUITests` (J104), `LoggerByHandTests`,
`ChannelTraceTests`, `LoggerByHandSheetTests`, `LoggerByHandUITests` (J105),
`LoggerLineUpTests`, `ConfigurationChoicesTests.anEditOfAnOlderCopyLeavesALoggerLinedUp`,
`WhoseFileTests` (a file that moved).

### What is read from another logger (#936)

The loggers lined up with a session are part of what it is read with (`SessionReading.loggers`, from
`LogbookMappings.reading(for:)`). `LogbookReferences.load` reads the session's own file as it always has, and then adds
**the channels that file does not have** (`joinLoggers(of:to:)`, `TelemetrySession.join(_:fields:)`): so the laps, the
sectors, the corners, the GPS and the length are the own file's, whatever another says.

- What the own file *has* includes what is worked out from it: beside a speed from the GPS, an ECU's wheel speed is not
  read. Of two other loggers with a channel, the first listed gives it.
- Never taken: the clock, the lap, the position and the distance, what describes the GPS receiver, and what the app
  works out itself (`DataAlignment.excludes(_:)`).
- Readings from before the own file begins or after it ends are left out, so the session is no longer than it was.
- A lap that another logger did not record from end to end is read without its channels (`TelemetrySession.covers`):
  its first or last reading, held for the rest of the lap, would be taken for what the driver did.
- The mapping and the processing in force for the session, its car's and all sessions' included, are for both files. A
  mapping's row that names a column a file does not have says nothing of that other logger's file. The own file is read
  as before: there such a row leaves the attribute without a channel, and the other logger's column is then the one
  read, which is how a car's Brake is pointed at its ECU.
- Calculated fields that read a joined channel are worked out with it, and Grip Used when the G is from the other logger.

`TelemetrySession.joinedRoles` says which channels came this way. Coaching, Lap Analysis, Replay, a comparison of two
cars, **Export Telemetry…** and `onboard coach` all come through `load`. **What does not read them:**

- **Every figure the Logbook keeps**: laps, top speed, corners, grip, performance runs. They come by `loadTimed`, or ask
  for `reading.withoutLoggers`, and `SessionReading.figuresKey` says nothing of the loggers, so no figure is due when one
  is lined up. A session held in memory with a joined channel is not used for them (`readWhatIsMissing`). The grip limit
  of a car is therefore never learned from an ECU's G meter.
- **A lap of the session drawn in a video** (`LogbookLapReading`, `loadForVideo`), so no video changes.
- The space the laps took, for track edges and aerial photos.

`SessionReading.key` has the bytes and the offset of each, so a session in memory, and what was made from it, goes when
a logger is lined up, moved or taken off, by Undo too (`LogbookReadings`). A logger whose file is gone or cannot be read
adds nothing and the session is shown without it; one that was not found is looked for each time the session is asked
for (`hasLoggerBack`), as its disk may be connected again.

Tests: `JoinedLoggerTests` (TelemetryKit), `LoggerReadingTests` (ProjectModel), `LoggerReadingFilesTests` (MediaKit).

## One drive, two files (#465)

RaceChrono exports a session as CSV v2, CSV v3 and `.rcz`, and a folder often holds more than
one. Their bytes differ, so the hash calls them different files, and the drive was entered twice:
two rows, two points in Trends. `LogbookEntry.isSameSession(as:)`
(`ProjectModel/LogbookSameSession.swift`) compares what the entries keep: the length of the log
(within 0.25 s or 0.05 %), the distance driven (within 1 m or 0.01 %; both known or both
unknown), the date (within a day — a CSV dates the session by its header to the minute, an
`.rcz` by its first sample), and the time of every lap that both number alike and call complete
(within 0.02 s). A distance is read through an attribute mapping (#931), so of two entries read through **different**
ones it alone does not make two drives: they are one when they share a complete lap, timed alike, or, sharing none,
when they overlap in time — one began before the other ended — and are not given to two different cars. With no
date on one of them the distance decides, as before. Which laps are complete is left to each format. Measured on one real session in
all three formats: the two CSVs read alike to the last digit, and the `.rcz` was 0.04 s longer,
0.02 m further and equal to a millisecond on the laps both called complete.

Strict on purpose: two cars in the same track session, or two loggers in one car, differ by
seconds and metres and stay two sessions; a drive exported again after its finish line was
corrected has other lap times and is its own session; an entry with no length recorded is never
taken for another. `Logbook.entry(sameSessionAs:)` is asked after the hash, in
`TrackDayImport.importOne` — the outcome is `.sameSession`, counted with the files already there,
and its line names the file the logbook has the session from — and in `ProjectLogbook.enter`, so
a video given the other export remembers the entry the logbook already has. The check comes
before a day is found or made, so a file that is not added leaves no day behind. Duplicates
entered before this are not merged: nothing in the logbook can be merged yet (#454).

## Taking it with you (#350)

`LogbookTransfer` (`ProjectModel/LogbookTransfer.swift`). **Export** writes the entries as the
same `.onboardsession` files the library keeps, plus `garage.json`, into a folder; with data files,
each session's file is copied under `Files/` as `<hash prefix>-<name>` and the written entry's
path points there, relative, with no bookmark. **Import** reads any folder of entry files: merge
by content hash — unknown bytes are added, known bytes skipped unless the arriving copy's
`modified` is newer, in which case it replaces the entry under the id the logbook already uses
(so videos keep their link); an entry whose path no longer resolves takes the copy under
`Files/` when there is one, or keeps the known entry's file; imported entries keep their own
`modified` (`Logbook.save(_:keepingModified:)`). **CSV**: one line per session with the numbers,
conditions and notes, and one per lap, RFC 4180 quoting, seconds and km/h, °C and ISO 8601 dates, so
a spreadsheet needs no parsing; **Markdown**: a table of the sessions and each session's laps and
notes, the air in the unit chosen in Settings (#651). The window exports what the table shows, so a scope or a search is the selection; the CLI
exports the whole book. Zip is left to the Finder.

## Personal bests (#351, Milestone E)

`PersonalBests` (`ProjectModel/PersonalBests.swift`) is queries over the entries: the best at a
circuit key, narrowed to a car and a year; the visits; the sessions that set a best when driven
(a chronological sweep per circuit and per circuit-and-car, which is what the window's star
means); and the text keys. At compile, `LogbookDerived` (MediaKit) reads the user's logbook —
`ProjectCompiler.logbookDirectory`, a scratch folder under UI tests — only when the video names
a key (`Project.usesLogbookKeys`) or has a timer against the personal best (`needsPersonalBest`):
the keys go into `LoadedProject.derivedDetails` and reach text through `ProjectDetails.adding`,
under any detail the user typed; the personal-best lap's session is read on demand and its
`LapProfile` handed to the timer through `ObjectContext.personalBest`, except when the best is
this very session (same bytes), where the session best already measures it. The timer's delta is
by distance into the lap, the one alignment a live readout can have across sessions.

## Trends (#353, with #332)

`CornerRecord`s — brake point, minimum speed, exit speed and time in corner of each corner of the
session's best lap — are read when an entry is made (`LogbookEntry.cornerRecords(of:)`, the
coaching detector and metrics on that lap) and kept with it, so corner trends across visits are a
read of the logbook, not of every file; entries from before get them on demand (*Read Their
Corners*). Each entry records which measurement read its corners (`cornerMeasurement`, #438;
`LogbookEntry.cornerMeasurement` is the build's): when a fix changes what is measured the number
steps, and Trends offers the same button for entries read by an earlier one, so a corrected
reading reaches the sessions already in the logbook. 2 is the first correction: braking that
begins after a corner has ended is the next corner's. 3 (#585): a corner most of the session's
laps do not find is not one of its corners. 4 (#598): a corner most of them find is one, though
the best lap drove through it. 5 (#794): at a circuit configuration whose turns the driver set by
hand in Name Turns…, those turns and no others, each placed on the lap where it passes them
(`HandSetTurns`). `LogbookTrends` (`ProjectModel/LogbookTrends.swift`) turns the entries at a circuit key
into dated points (best, optimal, rolling, and the spread of flying laps as consistency), a
sentence for the summary and VoiceOver, and per-corner trends: the latest visit against the one
before and the personal best's session, matched by the corner's label. The window's Trends view
(`LogbookTrendsView`, SwiftUI Charts, semantic colours, a tap on the chart opening the nearest
session) is the second of its two views. This is where #332's "did the plan work?" lives: the
plan on the circuit's definition says what was meant, the corner table says what moved.

**Filters and Before and After (#559).** `TrendsFilter` (`ProjectModel/TrendsFilter.swift`) narrows
the entries by tyre set, setup name, surface and weather before anything is read from them, so
every chart, the corner table, Before and After and Car against Car see the same sessions;
`choices(in:)` offers what the circuit's sessions in the chosen car noted, in the order driven.
`SetupComparison` (`ProjectModel/SetupComparison.swift`) splits what is left by one `SetupSplit` —
tyres, setup, surface, weather or any `SetupItem` of the sheet, offered only when two or more
sessions differ by it — and reads each side as a `Group`: each session's best averaged (what a
change does to a session rather than to one lucky lap), the best, the optimal, the spread, the
quickest time through each sector (only when every session was cut into the same ones), and each
corner's minimum speed and time averaged over the sessions' best laps. Its caveats say when one
side is a single session, or when the surface, weather or tyres also differed wholly between the
sides.

## Grip (#558)

`GripEnvelope` (TelemetryKit) is the combined G a car reached in each of sixteen directions round
the friction circle, the 98th percentile of each so a kerb strike does not set it, a sector with
too few points taking its neighbours'; it needs braking and cornering to say anything. `GripUse`
reads a lap against one: the mean share used while braking or turning, the share of the lap at or
above `nearLimit` (0.8), coasting, the RMS rate of change of the combined G as roughness, and per
corner the mean, peak and near-limit share and the *gap* — the lowest share between peak braking
and peak cornering, and the seconds under `gapBelow` (0.5). Every threshold is in `Options`.

An entry keeps `grip: GripRecord` — the session's envelope and its best lap's `GripTrace` (G every
5 m with the pedals and the corners) — read at entry and lazily for older entries (`gripMeasurement`),
so the lap is read again against a limit learned later. `GripRecord.turns` is the `TurnsKey` of the
circuit's turns its best lap's corners were found at and named by (#907): when it differs from the
configuration's definition — read before the key was kept, without the circuit's turns, or before
Name Turns… changed them — the Logbook reads the grip again in the background with the definition's
turns (`LogbookReferences.readFiguresAgain(of:in:tracks:)`), after every reload and whenever a
definition is saved or removed (`.trackDefinitionsChanged`). `CarGrip.limit` takes the car's entries
on the same kind of surface (damp, wet, drying and greasy are all wet; unnoted is dry), then the
same tyres and air within 8 °C when noted, letting the air and then the tyres go below two sessions,
and returns `CarGripLimit`: the median and the best envelope each way and the car's `gripAdjustment`
(the garage's `Car`, 0.5–2, kept in the garage like notes). Use is read against the best, scaled.

## Car against car (#354)

`CarVersusCar` (`MediaKit/CarVersusCar.swift`) takes the two cars' best entries at a circuit
(`PersonalBests.best(…, car:)`), reads both files in, and runs the two-session coaching analysis
with the first car's best lap against the second's — the same by-position reading as two drivers'
laps, the reference phrased as "the GR86's best lap" so the existing notes already name the car.
The corners are those found on the laps, by number, and not the circuit's own turns and names.
`sentences` turns each `CornerComparison` into one line (who is quicker, by how much, and where
the difference is: brake point, apex speed, exit speed, thresholds as the notes use);
`speedTraces` thins both profiles' speed channels for a chart. `CarVersusCarSection` sits at the
foot of the Trends view when the circuit has two cars; `LogbookModel.carComparison` keeps the
result per pair of sessions for the app's life.

## The season (#355)

`SeasonSummary` (`ProjectModel/SeasonSummary.swift`) composes a year — by `LogbookEntry.when`: the
day driven; for a file that carried no date, the date of the track day the session is on
(`dayDate`, which `Logbook.entries()` and `entry(id:)` fill in from the day and never write, #656);
and the day it was entered only for an entry on no day — out of what the entries already hold: distinct days,
sessions, complete laps, the sum of `distanceMeters` (new on the entry, from the distance channel),
the personal bests set that year (`PersonalBests.entriesSettingBests`), the best at each circuit
(`PersonalBests.best`), the corner that moved most either way (`LogbookTrends.cornerTrends` per
circuit, latest visit against the one before) and the open plans on the visited circuits'
definitions. `SeasonPage` is the view in the window and, with `forPrint`, the PDF through the same
`ImageRenderer` path as the coaching sheet; `SeasonCard` is the 9:16 picture, rendered to PNG.

## A day first (#392, v0.34.0)

Every tool a season is kept in groups sessions under a day or an event before anything else, and
the workflow the app is built around from v0.34.0 begins there: a driver *creates a track day*,
adds its sessions and clips, and gets coaching and videos from them. `TrackDay`
(`Sources/ProjectModel/TrackDay.swift`) is that record: the day (midnight, local calendar), the
circuit (catalogue id, else the name typed), the car and driver, the day's conditions (the default
for a session added to it), notes and tags, and the camera's clips (`ClipRecord`: the file by path,
bookmark and a fingerprint of its first mebibyte, the chapters that follow it, when the camera's
clock says it started and for how long, and the session it was matched to and how — #394 does the
matching). One `<uuid>.onboardday` file per day beside the entries, read and written through the
same `Logbook` (`days()`, `saveDay`, `removeDay(id:andSessions:)`, `sessions(of:)`).

An entry carries `trackDayID`. Entries from before days existed, or arriving from a build without
them, are put on one by `Logbook.ensureDays()`: the day with the same calendar day
(`date ?? added`) and circuit key, made from the entry (its car and driver copied) when there is
none. It runs whenever the window reloads and after a logbook import, and is idempotent, so a
logbook never has a session off a day. `Logbook.day(for:)` is the same find-or-make, which #393's
import uses to place a file that was not added to a chosen day. `LogbookScope.day` narrows the
window to one day and `LogbookFilter.days(in:days:)` lists them newest first with their counts,
an empty day included, since a day is begun before its files exist.

`LogbookTransfer` writes the days the exported sessions belong to and reads days back by id
(newer `modified` wins); the sessions CSV gains a `day` column with the day's label
("23 Aug 2026 · Sonoma Raceway"). An entry also records `durationSeconds` now, so a clip can be
matched to it by clock without reading the file again.

## New Track Day… (#393)

`NewTrackDaySheet` (`Sources/OnboardStudioApp/TrackDayViews.swift`): a `Form` of the date, the
circuit (a search of `CircuitCatalog` with the match chosen, or the name kept as typed), the car
(a text field with the logbook's cars in a menu beside it), the driver, the weather and surface
pickers and notes; Create saves the day, adds a new car to the garage, and chooses the day in the
sidebar. It opens from the toolbar, the empty state and File ▸ New Track Day… (⌥⌘N, which opens
the Logbook window with `LogbookModel.newDayRequested`). The sidebar's **Track Days** section
(`TrackDaySidebarSection`) lists `LogbookFilter.days` newest first, under a `DisclosureGroup` per
year when there is more than one — folded shut, except that `LogbookModel.choose(_:)` opens the
year of the day chosen (`openYears`, #485), so the selected row is never folded out of sight when
a second year arrives; choosing one narrows the table and puts `TrackDayHeader` above
it — title, date and count, car and driver as fields committed on Return or losing focus, the
`ConditionsEditor` (now over either an entry or a day) folded under *Conditions and Notes*, the
empty-day line, **Add Files…** and **Remove Track Day** (the sessions go with it, the files stay;
undoable, so no confirmation since #454).

A session that names no circuit has none (#455). `LogbookFilter.circuitKey(of:)` used to fall back
to the file's name, so every unrecognised file was a circuit of its own in the sidebar and two
files named alike were two visits to one place. The key is now empty for such a session;
`circuits(in:)` gathers them as one group, id `""`, titled *No circuit* and sorted last; the
table's Circuit column lists `LogbookEntry.namedCircuit`, empty for them, where `circuitTitle`
still falls back to the file's name as what to call the session (#667);
`PersonalBests`, `LogbookTrends.points` and `LogbookReferences.sessions(at:)` answer nothing for
the empty key. The video side asks the entry first: `LogbookDerived.circuitKey(for:session:entries:)`
takes the key of the entry the input was entered as (`logbookEntryID`), which is where a circuit
named afterwards is kept.

A circuit is named on the day. `TrackDayHeader` has a **Circuit** row holding `CircuitChooser`,
the control the New Track Day sheet uses (catalogue matches, `LogbookFilter.typedCircuits` — the
names typed before — and the text as typed); `Logbook.updateDay` carries the day's new circuit to
the sessions whose key was the day's old one, as it does the car. A session takes the day's
circuit on the way in as well: `TrackDayImport.file` when the chosen day's circuit was typed, and
`Logbook.assignDay(to:)` — used by the import with no day chosen and by `ProjectLogbook.enter` —
when a session with no circuit joins, by its date, a day that has one. `Logbook.day(for:)` dates
an undated session by its file (`fileDate`, the earlier of creation and last change) rather than
by the day it was added. `LogbookWindow.followTheChosenDay` keeps the sidebar's selection when a
day's label changes with its circuit.

The Testing menu's second-visit hooks say where the coaching fixture was driven
(`UITestSupport.secondVisitDay`): its file names no circuit, so two of its sessions are two visits
to one place only once that is said, as it is for a user.

A session takes its car and driver from the day when it is added, and that copy used to be final
(#453): correcting the day's car changed the header alone, and a session had no field of its own.
`Logbook.updateDay(_:)` — what `LogbookModel.saveDay` calls — writes the day and carries a change
of car or driver to the sessions that still have what the day had; one given its own keeps it.
`SessionCarFields` puts **Car** and **Driver** in a session's detail, committed like the day's.
Every Car field offers `LogbookFilter.knownCars(in:days:)`: the days' cars and the sessions', one
list, so the New Track Day sheet no longer prefills one name and offers another.

The toolbar's **Add Files…** (and a drop on the window) runs `TrackDayImport.run(…, day:)` with
the chosen day, so the sessions take its id, car, driver and conditions; with no day chosen each
file goes on the day `Logbook.day(for:)` finds or makes, and the report line ends ", in 23 Aug
2026 · Sonoma". `ProjectLogbook.enter` places a file added to a video the same way. The
request and the sheet live on `LogbookModel` (`trackDayRequest`), so the Testing menu's *Add
Fixture Sessions to Selected Day* can drive them.

A chosen day does not take a file that says it is from another (#456). The sheet runs the import
with `strays: .kept`: a session dated another calendar day than the day's, or whose trace was
recognised at another catalogue circuit, and a clip whose clock says another day, are read and
returned as `Outcome.waiting(Stray)` — nothing is saved for them, and no day is made. A file with
no date is not another day's, a trace no circuit was recognised in is not another circuit's (it
takes the day's, and `Report.notes` says so in the line), and a day with a typed circuit is
compared by date alone. The sheet then asks, and `TrackDayImport.place(_:onto:into:)` files what
was kept without reading it again: onto the day (the line notes *dated another day than this
one*), or with `nil` onto the day each file's own date and circuit say, exactly as an import with
no day chosen. The default, `strays: .ontoTheDay`, is what `onboard logbook add --day` does:
naming the day on the command line is the answer.

With no day chosen and `strays: .kept` — what the sheet always asks for — `run` goes through
`TrackDayImport.Apart` (#655), which reads each file (`read`, `probe`) before anything is filed
for it. A dated file is filed as soon as a second file of the batch shares its calendar day, and
the first of each day waits for that second, so a day's folder still arrives file by file and a
session is in before the recording that filmed it. A file still alone at the end is returned as
`Outcome.waiting` with `Stray.rest` — the track day most of the batch's sessions of that date went
on — when exactly one day of the batch holds two or more files; with none or several such days it
is filed on its own day unasked. A file dated a track day the logbook had before the batch is that
day's and never waits, nor does a file with no date. The sheet asks with the same three buttons
(`Stray.addTitle(chosen:)`), and `place(_:onto:)` files the answer.

The import is not the sheet's (#664). A `TrackDayImportRun` holds it from the files to the report
— the reports, the question, the car — and `ImportRuns.shared` holds every run not yet read to its
end; the sheet draws the run its request names (`TrackDayRequest.runID`). **Continue in
Background** sends the sheet away (`sendToBackground`), `ImportActivityBar` at the foot of the
Logbook's content column draws `TrackDayImport.Activity` for the oldest run in the background, and
when a run reaches its question or its report `ImportRuns.surface()` sets the request again on the
window it came from (`Home`: the Logbook's model or the video's), under a new `id` so the sheet
is made afresh. A window showing another sheet is left alone until that sheet ends
(`NSWindow.didEndSheetNotification`). A run ends only from its own buttons (`close`); a sheet
that goes with none pressed, because its window closed, puts a run still reading in the
background. Runs are read one after another, since two at once could each find the same file new.
`ONBOARD_TEST_IMPORT_DELAY` (seconds, under `-uiTesting`) makes a run wait before it reads, so a
UI test has a reading to send away.

## The day's clips (#394)

`ClipMatcher` (`Sources/MediaKit/ClipMatcher.swift`) is the clocks and nothing else:
`record(_:chapters:)` probes a recording (`MediaProbe`, every chapter's length summed), takes
its start from `TimestampSync.recordingStart` — a GoPro's GPS clock, a DJI or Sony sidecar, the
container's creation date — else the file's own date, and fingerprints the first mebibyte and
the length (a 20 GB clip is not read through); `match(_:to:)` gives the clip to the session its
span overlaps most, and when neither side has a clock to the only session of the day; a dated
session the clock rules out is never a match. `TrackDayImport.run` groups clips with
`CameraChapters.group`, imports the telemetry first so a clip and its log in one batch pair up,
then records each clip on its day (`Logbook.day(on:)` by the clock when no day was chosen),
matches it, and — for a clip with GPS and no session of its own — reads it as a session first,
as it was before days existed. New outcomes `.clip(_, session:)` and `.clipAlreadyThere`, with
lines in the user's words. The clock is tried first, as always. A recording put on a chosen day its clock does not say
(#757), whose clock overlaps none of the day's sessions, is taken to have a wrong clock: it goes with
the day's one logger session without a clip (`matchedBy: .onlySessionWithoutClip`), or is kept
unassigned when there are several or none — not handed to an undated only session by the fallback —
and is never read as a session of its own while the day has a logger session. Like a clip given by
hand, it is lined up by its picture on demand (`ClipRecord.isMatchedWithoutClock`).

**Where a clip starts on its session's clock (#928).** The Logbook owns this: the session's own
seconds at the recording's first frame, one for the whole recording whatever its chapters.
`ClipRecord.start(inSession:)` answers, in this order: a line-up the driver set by hand for that
session; the camera's clock, when it puts the recording inside the session; a line-up worked out from
its picture or sound, for a clip matched other than by the clocks; else `nil`. `ClipRecord.lineUp` holds the
first and the third, told apart by its `origin`. The field is written only for a line-up set by hand,
and absent means *worked out from the clip*, which is all a day saved before #928 can hold.
`ClipRecord.placement(in:_:)` says which rule answered, from the same code, in words the import
report uses (`Placement.phrase`); a recording that is its session's own data (`isRecording(of:)`)
has nothing to line up.

**The camera's clock to the fraction of a second (#971).** A day's file writes its dates to the whole
second, so a clip placed by its clock was up to a second early once the day had been saved, and not
where the editor put it. `ClipRecord.recordedAtSeconds` keeps the exact time beside `recordedAt`, which is
written as it always was: an earlier build ignores the new key and still opens the file. In a day saved
before, the key is absent and the time cut off (`hasTimeCutOff`). After the Logbook loads,
`LogbookModel.readClipTimesAgain` reads those clips' times again off the main thread
(`ClipMatcher.timesReadAgain`), mounting nothing, and `Logbook.keepClipTimes` keeps one only when it is by
the same clock and in the same second, so a replaced file never moves a clip. Each day is written once,
with no step of Undo and its `modified` as it was; a clip whose file is not at hand is tried at the
next launch. A session's own `date` stays to the second: it says which session a clip is matched to,
while a clip is placed by the clock of the log as read.

`ClipPlacing` (MediaKit) works a place out, for the Logbook and the editor alike: `byClocks`
(`TimestampSync`), then `byMotion` (`MotionSync`). `ClipPlacing.place` takes a clip through the
driver's line-up, the clocks and the picture or sound, and keeps only a convincing match; `ClipLineUps` runs it
in the background. The editor takes the two steps itself, because it applies a weak match with a word
of warning. `SyncSettings.syncOfData(whereFirstFrameIsAt:)` and `sessionTimeAtFirstFrame(data:)`
convert between the Logbook's session second and the pair of syncs a video keeps.

`LogbookModel.setLineUp`, `nudgeLineUp` and `clearLineUp` are the edits, each a step of the Logbook's
Undo (*Line Up Clip*, *Nudge Clip*, *Clear Line-Up*). Giving the clip to
another session clears its line-up (`ClipRecord.assign(toSession:)`).

**Line Up… (#929).** `LogbookModel.lineUp(_:clip:)` asks for it, from `SessionClips` in the
session's detail, the Session menu, the checklist, and Coaching's Watch when a clip could not be
matched; the Logbook window takes it to its Analysis view, and `LogbookAnalysisView` starts
`LapAnalysisModel.beginLineUp`. `ClipLineUpControl` holds which clip, its frame rate
(`ClipFrameRate.read`, off the main actor) and the match while it runs; `ClipLineUpPanel` is the
controls. The place itself is never held there: every press goes through the three edits above, and
the view reads the clip back from the logbook, so Undo needs nothing of its own.
`LapAnalysisModel.refreshFootage` compares each lap's picture by its clip and start
(`AnalysisFootage.source`), so a nudge shows at once. Only while lining up is the picture shown at
the exact frame, does the cursor hold still under a moving pointer, and are the laps chosen for what
the clip shows (`LineUpLaps`): on opening, and when a move takes the clip off them all, never
because the driver ticked others. `LineUpAction` is what a control does, one code for the panel and
for Session ▸ Clip Line-Up. `ClipPlacing.match` is the match on request: it skips the clocks and
answers a weak match too; the result is saved with `setLineUp`, so as set by hand, because one kept
as worked out would give way to the camera's clock. The words, the sizes of the steps and the laps
shown are in `ClipLineUpEditing.swift` and tested there. `LogbookChecklist.sessionToLineUp` is the
step's clip: the newest session's that is `.notLinedUp`. A video follows the line-up (#930).

In the window the day's header lists the clips with a pop-up of the day's sessions (a choice is
`matchedBy: .byHand`, and another session clears the clip's `lineUp`), the session detail lists its clips under *Clips*, and **New Video**
(`LogbookOpenRequest`: the entry, its clips' files with their chapters, a template, and what to
show next) applies the template, adds the clips (`addClips(_:ofSession:)`, chapters joined, each with its
`logbookClip`) and then the data file, and the Logbook's line-up seats them (below). The template is the one the last New
Video used (`logbook.projectTemplate`), Classic Dash to begin with; a pop-up offers them all.

**A video follows the line-up (#930).** A clip's `logbookClip` names its `ClipRecord` and session. After each
compile, and when `LogbookFollower` sees a clip of the Logbook change, `EditorModel.followLogbook` reads
what the Logbook says of the followed clips (`LogbookFollowing`, MediaKit) and `Project.follow` puts the
session's inputs in step, with no step of Undo; the document is marked edited only when a sync changed. A
clip the Logbook cannot place, has with another session, or does not have keeps the sync it was saved
with. When the Logbook has the session from another export, `LogbookFollowing.second` carries the seconds
over by epoch time or by the laps, else the video keeps its sync. `Project.updateInStep` is the way every
edit of an input goes in, so that a move, a head trim or a speed takes the session along; `layOut` places
clips just added. A clip added by hand is asked about once (`askForClips`): the camera's clock, never a
file's date, or a convincing match enters it in the Logbook (`ProjectLogbook.enter`). It does not follow
while another clip here may hold the data (`Project.clipsHolding`), nor when the driver lined the data up
since adding it (`HandLineUps`), and the driver is told so. The link is no step of Undo, so
`ClipEnrolments` puts it back when a step taken before it is undone. Clips just added are laid out, a
second camera in a corner, only until the video is saved (`ClipArrivals`).

`Project.questionToFollow` decides whether Follow the Logbook's Line-Up… asks: whenever something that
plays now would move, each part of a split clip counted, or the Logbook lacks a line-up the video has.
`Logbook.keepLineUps` takes the video's whole or not at all, and the video follows only when it did.
A clip of no session that is given to one moves to that session's day (`Logbook.give`). Between
compiles nothing is read from disk or mounted: `LogbookGlance` holds what the video needs.

## The window at launch (#395)

From v0.34.0 the Logbook is what opens when the app does (`.defaultLaunchBehavior` on its
`Window` scene, `Preferences.openLogbookAtLaunch`, Settings ▸ Logbook; `AppDelegate` opens no
untitled document while it is on). The welcome window's reasons to exist moved: starting a
video is the toolbar's **New Video** menu (a blank video, the built-in and user templates,
Open Video…, Templates… and the sample video; while a session is selected its Blank Video
and templates make the video from that session, under a heading that names it, and **New
Video Without a Session** is the empty one — #449, `LogbookWindow.shownEntry`),
recents are File ▸ Open Recent, and the template cards with their right-click management (#44,
J17) are the **Templates** window (`TemplatesWindow.swift`, Window ▸ Templates), which is the old
launcher view without its identity pane and video buttons. An editor no longer dismisses the
launch window: the Logbook stays behind the video, since the next session comes from it. The
UI tests launch with `-skipLogbook YES` (was `-skipLauncher`), so every journey that starts on a
blank video is unchanged; `LogbookLaunchUITests` starts with the Logbook.

## The ways out of a session (#397)

**Coach…** in a session's detail reads the video open on the session when there is one
(#462, `CoachingWindow.open(_:coaching:)`; see `docs/coaching.md`), else the session alone.
Beside it: **Compare With ▸** (`LogbookWindow.comparisons(for:)` —
`LogbookReferences.sessions` at the entry's circuit key; `best(in:besides:)` and
`lastVisit(in:before:)` name the first two for the entry they are offered on (#661): the personal
best or, when the entry holds it, the next best, and the quickest session of the day before the
entry's own) writes the chosen session onto the entry's `coaching.reference` as
`.logbook(entryID:lap:)` and opens the Coaching window on it, exactly the state the window would
have reached by hand; **Export Coaching Debrief…** is `LogbookModel.openAsProject(_:template:then:)`
with the Coaching Debrief template and `then: .debrief`, so the new editor puts the debrief sheet
up once it appears. It is disabled until the session has a clip on its day, with the help text
saying why.

The window is a three-column `NavigationSplitView`, as Mail is (#503): the sidebar, the content
(the sessions, Trends or the Season) and the session chosen, with its column widths. The toolbar
follows the columns — each column's `.toolbar` items sit over that column — so the list's buttons
stay over the list and **New Video** over the session however wide it is dragged. Before, the
detail was a pane of an `HSplitView` beside a two-column split view (#448), and the toolbar, laid
out across the whole window, ran under its edge: at 420 points New Track Day sat half over each.
The system inspector inside the content column was measured too: its toolbar did not follow its
edge either, and it lost the kept width. The session's column stays beside Trends and the Season,
with **No Session Selected** when there is none (a `NavigationSplitView` cannot hide its last
column while the sidebar shows). The toolbar shows no title: in the narrowest window (989 points)
the list's column was 460 wide, and "Logbook", the view picker and the list's buttons needed about
560, so AppKit pushed Add Files and Export over the session's edge. The window keeps its title for
the Window menu and Mission Control.

On macOS 26.7 a column's toolbar items do not go into the overflow menu when the column is too
narrow for them: they run on over the next column. So the list's column is never narrower than its
toolbar (#803). macOS 26.7 draws the view picker 318 points wide, 16 more than macOS 27 does, and
since the picker gained Analysis (#616) the picker and the list's three buttons take 471 points
there: Export or Import sat across the session's edge in the narrowest window. The column keeps
480 points before macOS 27 (the narrowest window is then 1,009 points) and 460 from it, where its
toolbar fits.

With the toolbar's labels shown (right-click the toolbar ▸ **Icon and Text**, #809) each item is
as wide as its label, which is wider than its button: "Export or Import" is about 86 points under
a 48-point button. The picker and the list's three items then take 617 points from the sidebar's
edge on macOS 26.7, measured to the end of Export or Import's label. In the narrowest window
(1,009 points, the list's column at 480) Add Files… ran 648.5–724 across the divider at 688.5,
Export or Import sat at 752–800.5 over the session, New Video was pushed to 854.5, and the
search field collapsed to a button. So the column's minimum follows the toolbar's display mode:
`ToolbarDisplayModeReader` observes the window's `NSToolbar.displayMode` (KVO, on the window's
toolbar too, which SwiftUI sets after the view joins the window), and
`LogbookWindow.sessionsColumnMinimum(for:)` gives 630 points for Icon and Text on every macOS,
and for Icon Only 480 before macOS 27 and 460 from it, as before. The narrowest window with labels
is 1,159 points on macOS 26.7; AppKit widens the
window by itself when the mode changes in a window narrower than that, and it stays wide when the
labels are hidden again. With the fix, in that window, Export or Import's label ends at 825
against the divider at 838.5, New Video and its label sit over the session, and the search field
keeps 216 points.

macOS 26.7's toolbar menu offers only Icon and Text and Icon Only. Text Only, which a preference
from an earlier macOS can still ask for (`TB Display Mode` 3 in `NSToolbar Configuration
logbook`), draws there exactly as Icon and Text does, icons and all, so it gets the same minimum.
macOS 27 lets the items spill too. With the column at its Icon Only 460, CI's run of
`LogbookColumnsUITests` on macOS 27 found Add Files… at 637–713 across the divider at 672.5 with
Icon and Text (run 48109301597). Its picker is 16 points narrower than 26.7's, so about 601
points are needed there; the column keeps the same 630, which leaves room for labels that 27
draws a little wider than measured here. Shorter labels were weighed and rejected: they would save
tens of points of the 137 needed, and "Export or Import" says what the menu holds. Sending items
to the overflow menu was not tried: SwiftUI's `ToolbarItem` has no say in it (AppKit's
`visibilityPriority` only orders what the toolbar chooses to put there), and #803's probe never
saw 26.7 put a column's item there, however narrow the column.

With labels the window is wider than CI's 1,024-point screen. AppKit then grows the window past
the screen's right edge rather than clamping it (measured on this Mac with the minimum raised past
its 1,710-point screen): the frames still read true, so the test checks the labelled modes on CI
too, but the window's corner is off the screen and cannot be dragged back. The Testing menu's
Show Logbook Toolbar as Icon Only therefore puts back the frame the window had before labels were
shown, and the test then widens it to the width it started at, so the next test does not inherit
an oversized saved frame.

Before #448 the detail was an `HSplitView` inside the detail
column, which gave the table and the detail their minimum widths and left the rest of the column
empty. The table's **PB** column comes first, as Mail's flags do: last, it was the first a narrow
table scrolled out of view.
The buttons are in `FlowLayout` rows in a `safeAreaInset` under the scrolling detail: one that does
not fit starts another row, and none of them scrolls out of view. **New Video** is one `Menu`
with a `primaryAction` — a split button — in place of a button and an icon-only menu beside it.

## Corrections and Undo (#454)

Logbook files are not a document, so there was no undo: a removal asked first and could not be
taken back, and a mistaken import was put right one session at a time. Every edit made in the
Logbook window now goes through `LogbookModel.edit(_:undo:_:)`, which reads the logbook before and
after and records the difference as a `LogbookChange`: each session and day it touched, and the
garage, before and after. Undo puts back, on each of those, what differs between the two, and nothing
else (`Logbook.apply`, `LogbookChange+Since.swift`, #1076). What the Coaching window, a video or a
background read wrote since stays, on another session or the same one: a corner marked, the weather looked
up, a link to an export. A field that both changed gets the value from before the edit. Where nothing
was written since, the session is as it was, with its own modification date. Redo does the edit again in
the same way.

What was read from a session's file is of one reading, and goes together. An edit that was not of the
laps leaves it alone; one that replaced it, as an import of a newer copy does, has it taken back whole;
and a lap left out is taken back by itself, with another left out since still out. The optimal and the
rolling lap are then empty until the file is read again, rather than of the wrong laps. An edit that gave
the session other laps takes a lap left out since with it. An attribute mapping set since is left alone
too: mappings have an Undo of their own (above).

The names come from what changed
(`LogbookEditName`: *Change Car*, *Change Circuit*, *Assign Clip*, *Remove 3 Sessions*). The undo
manager is the Logbook window's: an import from a video's window is not recorded, since on the
document's undo manager it would mark the video edited.

`Logbook.move(_:toDay:)` puts sessions on another day with the clips that are their picture; a
session that had its old day's car, driver or typed circuit takes the new day's, and what it says
of itself stays. `moveToOwnDays` puts each on the day its own date and circuit say. The table
selects several sessions; its right-click menu, the Session menu and the detail column of a
selection act on all of them, and rows dragged onto a day in the sidebar
(`LogbookSessionDrag`, a type declared in the app's Info.plist) are moved there.

## Before going back (#460)

A circuit chosen in the sidebar has a card above its sessions (`CircuitCard`), from
`CircuitBrief.make(entries:circuitKey:)`: the visits (track days), the personal best, the last
visit (its day, best lap and sessions), and the corners to work on — `LogbookTrends.cornerComparison`
reads the latest day's best session against the personal best's, and the three corners slower by
more than 0.05 s are listed with the braking point and apex speed differences. The plan is the
circuit's `NextSessionPlan` on its track definition, as the Coaching window keeps it (#330, #458);
the card edits it through `LogbookModel.savePlan`, one step of the Logbook window's Undo each, and
`TrackLibrary.forgetPlan` takes it away with its last experiment. `CircuitBrief.startingPlan`
begins one from the corners to work on. Only a catalogue circuit has a track definition, so a
circuit typed by hand shows the card without a plan. An empty day at a circuit shows the card too,
and New Track Day Here… opens the sheet with the circuit chosen (`LogbookModel.newDayCircuit`).

## Goals (#461)

A `Goal` is a target at a circuit (`circuitKey`): a lap time, a consistency (the spread of a
session's flying laps, `LogbookTrends.lapSpread`), or a corner's time through it or apex speed on
a session's best lap — in one car or any, by a date or not. Goals are a list in `goals.json`
beside the garage, and travel with an export. `GoalProgress.make` reads the sessions a goal is
measured on: the best so far, the latest, the first session that met it (reached), and what is
left. The circuit's card sets and lists them (`LogbookModel.saveGoals`, one step of the window's
Undo); Trends draws lap-time and consistency goals as dashed `RuleMark`s; `GoalNews.make` compares
the goals before and after an import's sessions for its report; Season lists the goals first
reached in its year.

## Runs and courses (#552)

A session timed in runs — an autocross, a hill climb, a stage — keeps on its entry what that
takes, so the file reads the same way whenever it is read again:

- `runLines`: the start and finish it is timed between. `readingSettings` hands them, with the
  importer, to everything that reads the file again — a reference, the personal best a video's
  Timer compares with, the Coaching window, a re-reading of its laps.
- `course`: a `CourseTag`, an id and a name, kept on every session of the course rather than in a
  list of its own. Renaming a course, saying a session was on another one or on a new one, is then
  an ordinary edit of entries and one step of the Logbook's Undo (`LogbookChange` already
  snapshots entries).
- `coursePath`: the best run's path every 4 m, to recognise the course next time.

A session is on the same course as another when both its lines are within 15 m of the other's and
the two paths are within 5 m of each other on average, measured both ways (`RunCourse.matches`). A
hill climb matches itself visit after visit; an autocross layout with a gate moved does not. The
first match wins, else the session starts a new course named *Course of 13 Nov 2026*.
A session whose lines moved stays on its course while they still match where they were, and also where
it is the only one on that course and the new lines match no other: they were put right, and the name
the driver gave stays.
`LogbookFilter.circuitKey` is `course:<id>` for a session on a course, so personal bests, Trends,
goals, the circuit card and *Compare With* keep a course apart from the venue's other courses and
its laps. `venueKey` is the circuit without the course — what a track day's circuit is compared
with, since a day is at a place, not on a layout. `title` is *Lot 4 – Course of 13 Nov 2026*, or
the course's name alone where nothing names the venue.

**Laps that do not count** (#554). `LogbookEntry.lapMarks` is the laps the driver left out
(`LapMark`: a moment inside the lap in the file's own time, and a reason — traffic, flag, off
track, other), pinned by time rather than number so a mark stays on its driving when the laps are
read again from another line. `readLaps` puts them on the session (`TelemetrySession.lapMarks`)
before reading anything from it, so `bestLap`, `optimalLap` (and `optimalSources`, the laps it is
spliced from), `fastestRollingLap` and the best lap's `corners` are read without those laps, and
each `LapRecord.notCounted` says why; `LogbookTrends.lapSpread` leaves them out of the flying
laps. Everything else — personal bests, Trends, goals, the Season, the circuit card, the import
report, the logbook references Coaching offers — reads those stored figures and follows without
knowing of the marks. `markLap(_:as:in:)` changes a mark and reads the figures again from the
session as the Logbook loads it; the Logbook window and the Coaching window (for a session, or
for a video whose data input has a Logbook entry) both go through it, one step of Undo. An
entry with no marks reads exactly as before, so no measurement is stepped: `optimalSources` fills
in the next time the laps are read. The video compile never applies marks, so a rendered video
counts every lap.

A run's `LapRecord` carries the driver's `cones` and `offCourse`. `isDNF` is a run that never
reached the finish or went off course; `officialSeconds(perCone:)` is the clock plus the cones,
`nil` for a DNF. For a session in runs `applyPenalties` makes `bestLap` and `bestLapNumber` the
quickest official time, so everything that reads the best — personal bests, Trends, goals, the
import report, the reference a coaching read starts on — counts cones without knowing of them;
`optimalLap` stays the driving's own. `readLaps` keeps a run's cones and off-course by its number
when the file is read again. The penalty per cone is the track day's (`TrackDay.penaltyPerCone`,
2 s when unset), copied onto each of its sessions in runs (`takePenalty(from:)`) wherever a
session joins a day — an import, `assignDay`, Move to Day — and when the day's changes, as a day's
car reaches its sessions. The laps CSV ends with `cones` and `official`.

`LogbookReferences.timeInRuns` times a session between another start and finish from its file, with no
video (#1021), and `retime` puts one in runs back in laps, off its course. Both are written by
`LogbookFigureWriter` and leave the entry as it was when no run finishes or the car makes no lap. Each
run then has the cones and the off-course of the one driven at that moment before
(`LogbookEntry.runs(of:was:)`), whatever its number, and `TimedRuns.lost` counts those whose run is gone. A
session that goes to laps, in a video too, keeps none of them: they say nothing of a lap. No lap and no run
goes across a stop of the logger: the detectors ask the session for its `recordings`, so what the sheet says of
a line before it is kept is what reading the file with it gives (#1094). `RunLines.suggested(in:)` is what the driving suggests, for a video and for the Logbook
alike, and `TimingPreviewer` says what a pair of lines gives before it is kept (`TimedRuns`).

In **Start/Finish and Sectors…** the two lines are `StartFinishEditor`'s `State.start` and `finish`, in force while
`isInRuns`; `line` is then the start, so the map, the picture and the arrow keys treat it as they do a start/finish line.
Nothing in runs reaches the circuit.

Entries come into runs four ways. A file whose own gates hold a start and a finish is read again
between them when it is added to the logbook or entered from a video. A video whose data file
is set to Runs, or whose lines move, brings its entry along after the next compile
(`EditorModel.syncRunsToLogbook`), and back to laps when it is set back. The sheet, as above. Entries written before
runs have none of these keys and are laps, as they were.

## On the command line (#398)

`onboard logbook new-day` (`--date`, `--circuit` as a catalogue search or id, else kept as typed,
`--car`, `--driver`, `--notes`) saves a `TrackDay` and prints its label and id; `days` lists them
newest first with their car, session and clip counts (`--json` for the records); `add … --day
<id | 2026-08-23> [--circuit]` runs the import onto that day (a date with more than one day asks
for the circuit or the id); `list` prefixes each session with its day's label. `ensureDays` runs
before `days`, so a logbook written by an older build lists correctly.

`onboard` adds no data file to a video, so it never asks whose a file is (#841): `logbook add`
enters each file as its own session, as it always has, except that a file the Logbook keeps as
another logger of a session is found as that session and not entered again.

## What comes next
v0.34.0 (#392–#398) turns the workflow round so it begins here: a day created first (#393 New
Track Day…), its clips matched to its sessions by clock (#394), the logbook as the window at
launch (#395), coaching straight from a session (#396), the debrief and comparisons from a
session (#397) and the same on the command line (#398).

## Performance runs (#553)

`measuresPerformance: Bool?` is the session's switch; `nil` is automatic, on for a logger's file
with no laps and no runs (`measuresPerformanceInForce`), so a straight-line log is measured as soon
as it is added and a track day only when asked. A camera's recording read as a session
(`isCameraRecording`: its file is an `.mp4`, `.mov` or `.360`) is not measured unasked, wherever it
was recorded (#677): a clip of the paddock has no laps either. Nothing is rewritten for the entries
that were measured under the earlier rule, any session with no laps: a recording that has
`performance` and no answer in `measuresPerformance` was measured then, and stays in force. `performance` holds what was measured, as
`PerformanceRuns.Result`: each attempt's speed times, distance times and trap speeds keyed by
measure, its slope and data rate, and each stop's speed, distance and time. It is written by
`readLaps(of:)`, with the laps, so whatever reads a file again — an import, a re-reading of laps,
`syncRunsToLogbook` — keeps it current. `readingSettings` hands the switch on, so the file is
measured in the reading itself (`ProjectCompiler.measurePerformance`) and not twice. Turning the
switch on in the detail reads the file again off the main thread (`LogbookModel.measurePerformance`)
and saves the entry as one step of the Logbook's Undo. An entry written before has neither field: it
is automatic, with nothing measured until its file is read again.

Personal bests in a straight line are kept per car, not per circuit, and nothing extra is stored for
them: `PerformanceTrends.points` reads every entry's `performance` (the launch and stop of the speed
unit shown, and the quarter mile with its trap), and `PerformanceTrends.bests` takes each car's
quickest, cars matched as `Garage.same` matches them and the first session to reach a best keeping
it. Trends draws the points; the garage card shows the bests.

