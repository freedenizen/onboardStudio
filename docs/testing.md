# Testing Onboard Studio

Every milestone is verified in three layers. Run the first two yourself after any change; the
third exists once the app has a GUI (milestone M4).

## 1. Automated tests

```sh
swift test                                  # everything (unit + fixture + media tests)
swift test --filter ImportersTests          # one target
swift test --filter "RaceChrono"            # tests whose name matches
```

- **TelemetryKit / Importers**: pure-function tests against the synthetic fixtures in
  `Tests/Fixtures` (RaceRender CSV, RaceChrono v3 CSV, GPX). Add a fixture and a test for every
  new format or parsing rule.
- **RenderKit**: pixel-probe tests render small frames with `FrameCompositor` and assert colours
  at known coordinates. Golden-image tests join in M3 (`UPDATE_GOLDENS=1 swift test` regenerates).
  A frame a golden rejects is kept as `<name>-actual.png`, with `<name>-difference.png` — white
  where it differs — in `GOLDEN_FAILURES_DIR`, or the temporary directory when that is not set;
  the failure says how much differs, by how much at most, and within which rectangle. CI sets
  the variable and keeps the folder as the `golden-failures` artifact of a failed Test job, so a
  golden that fails only on a runner (#447) leaves something to look at. A test can hand
  `assertMatches` a closure that renders the frame again; it is asked only after a rejection,
  and the failure then also says whether the second render matched.
  Every RenderKit suite that draws through Core Image carries `.gpu`
  (`Tests/RenderKitTests/GPUGate.swift`), the same gate for the compositor: goldens drawn while
  dozens of suites started at once came back about 1.5 % off on CI now and then (#447).
  `ONBOARD_GPU_TEST_DEADLINE=<seconds>` shortens its watchdog.
- **MediaKit**: real AVFoundation round-trips on `Tests/Fixtures/test-3s.mp4`: probe, build a
  composition, export, then decode a frame of the *output* and check the overlay is there. When
  `ffprobe` is installed the output is cross-checked with it; otherwise that test is skipped.
  Every suite that decodes, renders or writes media carries the `.media` trait
  (`Tests/MediaKitTests/MediaGate.swift`), which lets one such test run at a time across all of
  them: dozens at once under `--parallel` stalled CI's macOS 27 runners until the Test job's
  30-minute limit (#514, #529, #531). A media test still running two minutes after it was let in
  names itself on stderr and stops the test process, so a hang fails in minutes with the test's
  name; `ONBOARD_MEDIA_TEST_DEADLINE=<seconds>` shortens that, to see it work.

- **OnboardStudioApp**: the app's own views, laid out in a window that is never shown, for what
  AppKit makes of their sizes. `EditorColumnTests` holds the editor's column to one least size,
  whatever rows it shows: on macOS 27 a least size that changed as a data file was split made the
  window lay itself out until AppKit stopped the app (#935). It can only hold the size; the loop
  itself has been seen on CI's macOS 27 alone. `EditorWindowTests` puts the editor in a
  window with its toolbar, on the 674 points CI's screen has for one, and shows it every bar, lane
  and panel (`EditorState`): the window comes down to that height, stays as it was put, and holds
  all it shows. A new row that comes and goes gets a case there. A view laid out without a toolbar
  shows none of this, as split views count the toolbar into their least height.

**No test reaches the user's own files.** `SupportFolder` (`ProjectModel`) is where the Logbook, the
tracks, the templates, the aerial photos and what is measured from videos are kept, and in a test run
it is an empty folder in the temporary directory, one for each test process, whatever the test names
or forgets to name (#935). A test run is told by the program that runs it: SwiftPM's helpers or
`xctest`. `UITestSupport.isActive` is true there too, so reading the Logbook asks nothing of the network
or, for the aerial photos' keys, the keychain. A test sets none of this. Name a folder of the test's own
when it writes, as suites share the process's. Preferences are not covered: a test names a
`UserDefaults` suite of its own.

swift-testing runs suites **in parallel in one process**, so a test never writes a process-wide
setting. (Xcode 27.2 gives each test target a process of its own; do not count on it.) For the logbook a compile reads, scope it to the test's own task with
`ProjectCompiler.$scopedLogbookDirectory.withValue(folder) { … }`. Never set
`ProjectCompiler.logbookDirectory` in a test: two suites that set and restored it raced each other
(#431).

CI runs the same suite on every pull request together with the two lint jobs, the XCUITest
journeys and the commit signature check; those are the required checks, and a PR cannot merge
until they pass. A run asks for a Mac only for what the change can affect
(`Scripts/ci-changes.sh`, with its cases in `Scripts/test-ci-changes.sh`): documentation alone —
`docs/`, `.claude/` and the Markdown files at the top of the repository — runs neither Lint nor
Test, and the XCUITest journeys run when anything they are built from changed: the app, a
library it links (everything under `Sources/` but `Sources/OnboardStudioCLI/`), the fixture
files in `Tests/Fixtures/`, the UI tests, `Package.swift` and `Package.resolved`, `project.yml`,
`ci.yml`, the two `ui-shard` workflows, that script or `Scripts/resolve-packages.sh`. The
packages are downloaded once, by `UI tests (build)`, and handed to the shards with the built
products; a shard that fails with **Package download** could not resolve them, and no test ran
(#779). A release's version bump — the version line of `project.yml` and of
`Sources/ProjectModel/Version.swift` — does not count. A library was not in that list until
#695: a change to one reordered the Logbook's sessions and merged with two journeys broken and
unrun (#693). What a PR does not wait for runs afterwards: the push to
`main` repeats the suite with coverage and, when red, opens the issue labelled `main-red` —
unless the pull request was up to date with `main` and left it with exactly the tree its own run
passed on, in which case there is nothing new to test and the push run says so (#646); the
**Nightly** workflow
runs the ffprobe-backed media tests (no PR runner has ffprobe, so they skip there), a headless
`onboard render` of the fixture project, an unsigned app bundle, the command-line archive packed
as a release packs it and run from where it is unpacked (`Scripts/make-cli-archive.sh`, #662) and
the overlay benchmark against a budget, and opens `nightly-red` when it fails. A second job of the
nightly runs the optimised build, which nothing else does (#675): `Scripts/smoke-release.sh cli`
builds `onboard` as a release builds it, adds `Tests/Fixtures` to a logbook twice, and then a file with no laps
at a circuit whose line ships with the app, which is to time it (#989); and
`Scripts/smoke-release.sh app` runs one XCUITest class (`TrackDayUITests`, which adds a day and adds
it again) against a Release build of the app. The crash of #653 — the released app going down
whenever a folder already in the logbook was added again — showed only in an optimised build, and
both halves walk that path. Run either by hand the same way; `app` takes the screen. Code scanning is the **CodeQL** workflow:
the workflow files and the Python scripts are scanned on every PR, and Swift — which CodeQL reads
by compiling it, half an hour on a Mac — every Sunday, or on request from Actions ▸ CodeQL ▸ Run
workflow; a Swift scan that fails opens `codeql-red` (#648). Locally, `Scripts/test.sh quick` skips the two-hour session and the
fuzz suites; `Scripts/test.sh full` is what CI runs.

Fuzz suites mutate every fixture (byte flips, truncation, inserted garbage, digit storms) with a
fixed seed and feed them to every importer, the GPMF/MP4 readers, the expression parser and the
spherical-metadata reader; throwing is fine, crashing or hanging is the failure. Raise the
iteration counts locally when hunting a bug; CI runs the committed counts.

### The real publishers of aerial photos, with your own keys

Local only. Every other test of the five sources that want a key (Denmark, Finland, New Zealand, Mapbox and MapTiler)
answers from a stub, so none shows that a publisher takes a right key and sends a picture the app can read.
`RealAerialKeysTests` (#951) asks them, with keys of your own:

```sh
Scripts/test-aerial-keys.sh               # Denmark, Finland and New Zealand
Scripts/test-aerial-keys.sh --companies   # Mapbox and MapTiler too
```

Nothing else asks them. The script sets `ONBOARD_AERIAL_ASK=1` for its one run; without that, `swift test` and
`Scripts/test.sh` neither open the file of keys nor look for keys in the environment, and the five tests are skipped with
the script's name as the reason.

It prints a line for each: *works, and a picture of … pixels was read*, *refused*, *no requests left on the account*,
*no answer …*, or *skipped* with the reason. It fails when one that was asked did not both take its key and send a picture.

**Where the keys go.** In a file outside the repository, `~/.config/onboard-studio/aerial-photo-keys.env`. To make it:

```sh
mkdir -p ~/.config/onboard-studio && chmod 700 ~/.config/onboard-studio
```

```sh
(umask 077; printf 'ONBOARD_AERIAL_KEY_%s=\n' DENMARK FINLAND NEW_ZEALAND MAPBOX MAPTILER >> ~/.config/onboard-studio/aerial-photo-keys.env)
```

Open it in an editor and paste each key after its `=`. The [user guide](user-guide.md#countries-that-want-a-key) says how
to get them. A line left empty is a publisher that is skipped. An environment variable of the same name comes before the
file, and `ONBOARD_AERIAL_KEYS_FILE` names another file.

**What is asked.** The same check as **Check Key** in Settings and, when the key works, one picture of about a hundred
metres of a well-known square, never a circuit: a handful of requests to each. A government's photo goes through a temporary
store that is removed; a company's is never on disk.

**Mapbox and MapTiler are asked only when you say so**, with `--companies` (`ONBOARD_AERIAL_ASK_COMPANIES=1`, on top
of the first switch). Their terms allow requests a person asked for and no automated ones, and the requests count on your
account. Keep that switch out of loops, hooks and CI.

**Keys stay out of sight.** No test's name, message or error has a key or an address in it, and
`RealAerialKeysPrivacyTests` holds them to that with a made-up one, on every run. The script does not read the file: the
tests do. CI has no keys and never sets the switch.

### UI tests (XCUITest)

`UITests/OnboardStudioUITests` drives the real app through its windows, menus, inspectors and sheets,
one class per user journey in [journeys/](journeys/) (see [user-journeys.md](user-journeys.md)). Run them with
`Scripts/ui-tests.sh` (or `Scripts/ui-tests.sh JourneyUITests` for one class); CI runs them in the
**UI tests** job and keeps the `.xcresult` on failure. The app is launched with `-uiTesting YES`,
which adds a **Testing** menu that adds the fixture files (open panels cannot be scripted) and with
`ONBOARD_TEST_EXPORT_DIR` so exports skip the save panel. Icon-only controls carry accessibility
identifiers (`toolbar.*`, `transport.*`, `object.<label>`, `input.<label>`, `tour.*`, `export.*`,
`sync.*`, `status.message`); text controls are found by their titles.

The Debug build the UI tests run is **`com.freedenizen.onboardstudio.dev`**, a different app to
macOS from the installed one (#293). Sharing the installed app's identifier, test runs filled its
**recent projects** with throwaway projects that were then deleted, emptying the list, and wrote
its preferences. Each launch also gets its own folder for the user's templates
(`ONBOARD_TEST_TEMPLATES_DIR`) and for picture-motion measurements (`ONBOARD_TEST_MOTION_DIR`, #288).

**Window frames** (#1005). The app keeps each window's frame in its preferences (`NSWindow Frame logbook`), and a fault
that made the Logbook taller than the screen in one test left it so for every test after it. Under the UI tests the app
now puts a saved frame back as soon as it is written (`UITestSupport.keepWindowFrames`), so no launch leaves one other
than it found it, however it ends. A test that needs a size asks the app for it: `launch(logbook: true, extraArguments:
Self.atFirstLogbookSize)` and then `expectLogbookAtFirstSize()`, which fails there and then if the window does not have
it. That size is 1,009 × 620: the app asks for 1,000 points, and the window is never narrower than its columns, which
take 1,009 before macOS 27. Do not drag the corner for that: it may be off the screen or under a sheet.

**Two queries that fail far from their cause.** A `.buttonStyle(.link)` button is a link in the accessibility tree:
`app.links["…"]`, not `app.buttons`. And never ask `value CONTAINS` (or `BEGINSWITH`, `MATCHES`) of elements of any type: a
slider's value is a number, the string operator throws on it in the app's automation support, and the query hangs until
"Timed out while evaluating UI query". Ask it of `staticTexts`, or read one element by its identifier.

**Waiting for something** (#1034). XCTest's own waits, `waitForExistence(timeout:)` and `XCTWaiter`, pause for about a
second before their first look, and a shard made about 750 of them for things that were already there. The suite has waits
that look first, in `OnboardStudioUITestCase+Waits.swift`:

| The next line | Wait with |
|---|---|
| waits again, or calls a helper that does (`menu`, `testing`, `expect`) | `element.isThere(within: Self.timeout)` |
| clicks that same element | `element.isReady(within: Self.timeout)`, which also gives it time to be enabled and in reach |
| reads something once (`.exists`, `.value`, a count), types, reveals, or clicks something else | `element.waitForExistence(timeout: Self.timeout)` |

`expect(_:toRead:)`, `expect(_:toContain:)` and `expectStatus(containing:)` look first as well; give them `settled: true`
in the cases of the last row. Use the patient wait, too, where the thing waited for may be left from before: a detail
that the last row chosen also had, or a value that is meant not to change. There a first look passes on the old one.

**A new fixture row in the Testing menu** (#1106). The app's Testing menu (`UITestCommands.swift`) is how a test loads a
fixture. A row goes in the submenu it belongs to: **Videos and Files**, **Data and Projects**, **Logbook Sessions**,
**Logbook Clips and Display**, **Documentation Screenshots**. The top level is for what most tests use. A test names the
row alone, `testing("Add Fixture Camera")`, which finds the submenu that holds it, so a row can move without its callers
changing and no two rows may have one title. A submenu cannot hold another.

A CI runner's screen shows 671 points of a menu, and a row past that cannot be clicked: the test that wanted it fails
after a whole run as if the app were at fault, and a development Mac's taller screen hides it. So
`Scripts/check-testing-menu.sh` (Lint (fast) and the pre-commit hook) counts each menu's rows at 24 points and its
dividers at 11, and allows 600, which is 24 rows. Over that it names the menu and its count: move rows to another submenu
or start a new one. It prints the room left in each, and it fails too on anything in the menu that it cannot count: keep
the declaration to `Button("…")`, `Menu("…")` and `Divider()`. Its cases are in `Scripts/test-check-testing-menu.sh`.
`ProjectUITests.testEveryMenuOfTestingFitsTheScreen` holds the real menus to the same height on the runner.

**A test that passes only on its retry** (#847). On CI each shard runs a failed test once more
(`-retry-tests-on-failure -test-iterations 2`), so a flake leaves the shard green. It is not
silent: the shard adds a line to the open `flaky-tests` issue naming the run, the shard and the
result bundle, and keeps that bundle as an artifact just as a failed shard does —
`ui-tests-xcresult-<shard>-<attempt>`, where the attempt is `first`, or `again` when the shard
ran on a fresh runner after a hang. A shard with no flake and no failure keeps no bundle.
The bundle holds both attempts of the test, so the failure is there beside the pass. The
artifact is the bundle's contents (`Info.plist`, `Data/`), so download it into a folder named
as a bundle (outside a checkout, add `-R freedenizen/onboardStudio`):

```sh
gh run download <run-id> -n ui-tests-xcresult-2-first -D flake.xcresult
xcrun xcresulttool get test-results tests --path flake.xcresult   # "First Run": Failed, then "Retry 1": Passed
xcrun xcresulttool export attachments --path flake.xcresult --output-path out
```

`get test-results summary` lists no failure for such a test, because it passed in the end; read
the `Repetition` nodes of `tests` instead. In `out/manifest.json` the failed attempt's screenshots
and screen recording carry `"repetitionNumber" : 1`. A pull request from a fork cannot write to
the issue, but its shard keeps the bundle all the same. Artifacts last the repository's default
90 days, so a line on the issue older than that names a bundle that is gone.

**How full a shard is** (#1032, #1109). The journeys run on five shards, because five is all the macOS jobs
the account runs at once (#727). A level shard carries about 50 minutes of tests and its step gets
90. Nearly all of that is tests: starting `xcodebuild` and ending it takes half a minute. The same
shard takes up to 1.16 times as long on a slow runner, where every test is slower together, and a
retry adds up to two minutes for each test that failed first. Each shard writes its time and its
share of the limit to the run's summary page, and past 75% it adds a warning, **UI shard near its
limit**. That means the suite has grown rather than that the runner was slow: level the shards by
moving `// ci-shard: N` lines, or raise `LIMIT_MINUTES` in `ui-shard-run.yml`, where the limit's
arithmetic is written down. To see what each test took:

```sh
gh run view <run-id> --json jobs --jq '.jobs[] | select(.name | test("runner / tests")) | "\(.databaseId) \(.name)"'
gh api repos/freedenizen/onboardStudio/actions/jobs/<job-id>/logs | grep -E "Test Case .* (passed|failed) \("
```

A first runner that hung is green too, and shows a short time that is not the shard's load: read the
fresh runner's.

**The 3D replay** (#414) has no golden images: GPU snapshots differ across machines and GitHub's
macOS runners may have no Metal device. Its tests build the meshes and the SceneKit scene without
a GPU and drive the cameras (`ReplayMeshTests`, `TrackSceneTests`); the window's journey is
`ReplayUITests`.

**Documentation screenshots** (#304) come from the same machinery: `DocumentationScreenshots` opens
a real project, applies Cockpit with Graph, shows mph (by the app's own setting) and takes the
editor, an inspector, the export sheet, Frame Picture, Compare Laps, the Logbook, the Attributes
window on the Logbook's session, the Replay window and the Templates window.
`Scripts/screenshots.sh` runs it and writes them to `docs/images/` (JPEG where the picture shows
footage, PNG otherwise). It needs a project that is not in the repository, so CI skips it:

```sh
TEST_RUNNER_ONBOARD_SCREENSHOT_PROJECT=/path/to/Sonoma.onboardproj \
TEST_RUNNER_ONBOARD_SCREENSHOT_TIME=687.3 Scripts/screenshots.sh
```

The project is never saved, and its name is in the title bar of six of the pictures, so run from
a copy with the name to show. The Logbook is taken at the size your own Logbook window was left at.
The published pictures show the Sonoma session with the owner's permission; retake them only from
footage you may publish.

The circuit card, Trends and Season pictures (`circuit-card.png`, `trends.png`, `season.png`, #542)
need a season of visits that no real logbook should give away, so their logbook is invented.
`Scripts/make-screenshot-logbook.py <folder>` writes fourteen RaceChrono CSV v3 sessions: an invented
loop beside Thunderhill Raceway Park driven by a lap simulation, getting quicker from March to
October, and one visit to Laguna Seca. To retake the pictures:

1. Import the sessions into a scratch home, never the app's logbook:
   `onboard logbook add <folder> --car Miata --logbook <home>/Library/Application\ Support/OnboardStudio/Logbook`.
2. Copy `dist/OnboardStudio.app`, give the copy its own bundle identifier, re-sign it ad hoc with
   the original entitlements, set its `speedUnit` to `kph` and its `distanceUnit` to `km` (these
   three pictures are metric), and open it with `--env CFFIXED_USER_HOME=<home>`, which moves
   Application Support (logbook and tracks) but not the preferences — hence the separate bundle
   identifier.
3. On Thunderhill's card: **Make a Plan in Coaching…**, walk to **Plan for Next Time**,
   **Save Plan**; **Add Goal…** with 1:10.50 and 1:12.50.
4. With the Logbook window 1320 points wide, so that the middle column is 790 beside the session's
   detail: take the card at the top of the Sessions view with the circuit chosen, then Trends as
   far as the corner table, then Season, each at full density.

The card's line about the start/finish reads better once the circuit has one: on the card,
**Start/Finish and Sectors…**, **Suggest from the Data**, **Done**.

The sheet's picture (`start-finish.png`, #934) shows a clip, so it is the Sonoma session again, in
the same copy on a home of its own. Launch the copy with `-uiTesting YES -logbookFrame 1369x862`
and `ONBOARD_TEST_SCREENSHOT_PROJECT` set to the copy of the project, from **Testing ▸
Documentation Screenshots** choose **Open Screenshot Project** and **Enter Screenshot Project in
Logbook**, and close the project. On the session, **Start/Finish and Sectors…** and **Suggest from
the Data**; take the Logbook's window (`screencapture -o -l <window id>`, which leaves the rest of
the screen out) and cut the sheet out of it. Cancel the sheet: nothing is kept. `logbook.png` can be taken from the same window before
the sheet is opened, with the day and its session chosen.

## 2. Headless checks with the CLI

The `onboard` tool exercises the same libraries the app uses, without the GUI:

```sh
swift run onboard probe path/to/session.csv            # what channels/laps were read?
swift run onboard probe session.csv --at 95.5          # interpolated values at a time
swift run onboard probe session.csv --json             # machine-readable
swift run onboard coach session.csv                    # where a lap lost time against the best, corner by corner
swift run onboard coach session.csv --reference rolling --lap 5 --json   # against the fastest rolling lap, as data
swift run onboard coach session.csv --lap 5 --markdown                   # the debrief sheet as Markdown
swift run onboard coach session.csv --lap 5 --align position              # two laps of one session matched by place
swift run onboard coach session.csv --reference logbook:pb                # against the logbook's personal best here
swift run onboard logbook add ~/TrackDays/2026-08-23 --car Miata          # a day's files into the logbook
swift run onboard logbook list                                            # what the logbook holds
swift run onboard logbook export ~/Desktop/Logbook --with-files            # the logbook as a folder, data files beside
swift run onboard logbook export sessions.csv                              # one line per session (--laps: per lap)
swift run onboard logbook import ~/Desktop/Logbook                         # merge a folder back, by each file's bytes
swift run onboard render --project my.onboardproj --out clips --corners opportunities   # one clip per corner that lost time
swift run onboard render --project my.onboardproj --out debrief.mp4 --debrief            # cards + the top corners as one video
swift run onboard render --project my.onboardproj --out debrief.mp4 --debrief --narrate  # the same, read aloud

swift run onboard render --video clip.mp4 --out out.mp4 --range 0:10      # M2 pipeline check
swift run onboard render --video clip.mp4 --out out.mp4 --preset 720p --codec hevc --speed 2
swift run -c release onboard bench --project my.onboardproj --export --codec hevc --seconds 60   # M14 speed check
```

`coach` is the check for the coaching analysis against real data: on the reference Sonoma
session (`ONBOARD_SAMPLES_DIR`, never committed) it must find 12 corners, report the optimal lap
within a few hundredths of the Sector Times panel's theoretical time for the same sectors, and a
rolling lap no slower than the best lap. The numbers it last gave are in `docs/coaching.md`.

`render` re-encodes the clip through the AVFoundation composition and custom compositor with a
burned-in project-time stamp. Open the result in QuickTime Player: the clock in the corner should
start at 0:00.00 and advance smoothly, audio should be intact, and `--range`, `--start-position`
and `--speed` should shift/scale exactly as their values say. This is the quickest way to confirm
the pipeline on a file from *your* camera.

## 3. Manual QA scripts (from M4)

Each GUI milestone adds `docs/qa-mN.md`: a short numbered script of clicks and expected results
(import a video and data file, drag the sync slider, place a gauge, scrub, export). Run it once
before tagging a release.

## Per-milestone checklist

| Milestone | What to run | What to look for |
|---|---|---|
| M1 telemetry | `probe` on your own logs | Every channel you expect is listed with sensible min/max/Hz; laps match the logger app |
| M2 media | `render --range 0:10` on your own clip | Plays in QuickTime, timestamp visible, audio in sync, size/fps as requested |
| M3 objects | `render --project Tests/Fixtures/slice.onboardproj --out slice.mp4`, then your own project (`docs/project-format.md`) | Gauges move with the data, track map dot follows the car, lap timer resets at the line; golden images in `Tests/Fixtures/Goldens` show what each object should look like |
| M4 app | `docs/qa-m4.md` | Preview frame == exported frame at the same time |
| M5 inputs | `docs/qa-m5.md` | Rotation/mirror/crop/colour/chroma key change the preview immediately; volume, balance and channel selection are audible; MTS files import when ffmpeg is installed |
| M6 data | `docs/qa-m6.md`; `probe file --lap-line lat,lon,heading` on your own log | Detected lap times match your logger app; channel mapping fixes a mis-detected column; calculated field shows in Text Data |
| M7 gauges | `docs/qa-m7.md`; goldens in `Tests/Fixtures/Goldens` (`gauge-*`, `bar-*`, `graph-*`, `gear-*`, `lapcounter-*`, `timer-delta-*`) | Every designer option changes the preview live; a `.onboardstyle` round-trips; the delta timer reads 0.00 on the best lap |
| M8 timeline | `docs/qa-m8.md`; `TimelineMediaTests` exports a two-camera switch at 1.5 s and pixel-probes both sides | Segment badges show what is set where; a camera switch lands on the same frame in preview and export |
| M9 templates/export | `docs/qa-m9.md`; `ExportOptionsTests` (lap-range duration, key-colour and ProRes-alpha exports, missing media) | A lap export is exactly the lap long; a transparent export composites cleanly in another editor; templates rebind to new inputs |
| M10 GoPro/FIT/auto-sync | `docs/qa-m10.md`; `GPMFKitTests` build a synthetic MP4 with a `gpmd` track; `FITImporterTests` encode a FIT file in-test; set `ONBOARD_SAMPLES_DIR` to also run against a real HERO13 clip | Use Embedded GPS gives a moving map from the video alone; adding a RaceChrono file next to the GoPro clip syncs to within a second without the wizard |
| M11 scripting | `docs/qa-m11.md`; `ScriptingTests` (data API, canvas pixels, error badge, examples, RaceRender-style names, frame budget) | An example script draws live; a typo shows a badge and an inspector message, never a crash; the busy-script test stays under 4 ms/frame |
| M12 lens/360/maps | `docs/qa-m12.md`; `LensUnwrapTests` (synthetic equirectangular and fisheye sources on both kernel backends, golden), `SphericalMetadataTests` (uuid box present, file still decodes, ffprobe reports a spherical mapping when installed), `TrackMapExtrasTests` (two-vehicle and map-background goldens) | A 360° clip shows a flat, pannable view; a tagged export plays as a panorama in QuickTime Player; a second data input appears as a second dot; the map picture of a project saved with one lines up with the outline |
| M13 motion sync / YouTube / sidecars | `docs/qa-m13.md`; `SignalCorrelationTests`, `MotionSyncTests` (a synthetic clip with motion bursts is written with AVAssetWriter and matched against a shifted speed log), `YouTubeKitTests` (device flow, token refresh and a resumable upload with a dropped chunk against a mock Google served by a `URLProtocol`), `DJISRTTests`, `CompanionTelemetryTests` | Auto-Sync by Motion lands within a second of the manual sync on the real project; `onboard sync` prints a convincing match; a DJI clip's SRT is offered as sidecar data; an upload reaches YouTube after the device-code sign-in |
| M14 performance/hardening | `onboard bench [--export]`; `LongSessionTests` (two-hour 20 Hz session, memory flat, frames quick), fuzz suites (`ImporterFuzzTests`, `GPMFFuzzTests`, `ExpressionFuzzTests`, `SphericalFuzzTests`) with fixed seeds; `docs/parity.md` | 4K HEVC export faster than real time on Apple silicon; resident memory flat over a long export; no importer crashes on mutated files |
| M15 guided experience / video editing | `docs/qa-m15.md`; `VideoEditingModelTests` (crop composition, zoom window, decoding defaults, chapter naming), `ClipSequenceTests` (clips play back to back in one track; trim and speed cover the sequence) | A new project explains itself; GoPro chapters join as one video; the video lane moves and chains clips; camera framing reframes every video at once |
| 0.18 see-through overlays | `GlassCockpitModelTests` (wheel scale/sign/limit, channel binding for degrees/radians/normalised, template binds when data arrives, old files decode), `steeringWheelMarkerTurnsWithTheAngle` (golden + marker position), `gradientShapeFadesAndTheOverlayLayerCanFade` | The Glass Cockpit template renders a turning translucent wheel over real footage; `onboard render --template "Glass Cockpit"` applies a built-in template by name |
| 0.17 native lap deltas | `LapDeltaChannelTests` (every lap against the session best, zero on the best lap, short fragments cannot be best), `LapDeltaReferenceTests` (sample-by-sample against the user's `racechrono_add_deltas.py` output, gated on `ONBOARD_SAMPLES_DIR` + `ONBOARD_DELTA_REFERENCE_CSV`), `deltaBarGrowsEitherSideOfZero`, `deltaSettingsKeepOldFilesUnchanged` | Delta bars, graphs and readouts work from a plain RaceChrono export with no external script |
| 0.16.2 adding videos | `InputPlanningTests` (first recording opens a lane, duplicates skipped, a second recording opens its own lane, later chapters join the recording they continue, template objects bind to the inputs that arrive), `RecordingGapsTests` (no clock = no gap; real GoPro chapters butt together and recordings are minutes apart, gated on `ONBOARD_SAMPLES_DIR`) | New from Template shows its gauges, they bind to the video and data added afterwards; two recordings play in sequence on their own lanes instead of stacking |
| M16 timeline editing | `docs/qa-m16.md`; `ClipModelTests` (both clip forms decode, chapter grouping, snapping), `ClipEditingTests` (per-clip trim and gap shape the track and render black gaps; a rotated chapter keeps its orientation end to end) | Dragging a bar's edge trims it; the magnet snaps to edges and the playhead; ⌘= zooms the timeline; dropped GoPro chapters become one input |
| M17 viewer pan / clip speed / overview | `docs/qa-m17.md`; `ClipSpeedTests` (a double-speed clip takes half the sequence and shows the right frame; speed decodes) | Dragging the zoomed picture pans it; a clip's Speed field shortens the bar; the overview strip scrolls the zoomed timeline |
| 0.19 launcher, CAN bus, steering auto-detect | `TurnDirectionTests` (yaw rate from GPS heading, correlated with the steering channel, picks the sign), `LogbookLaunchUITests` (the launch window since v0.34.0) | A RaceChrono CAN export files channels as `canbus:`; the steering wheel turns the way the car does without being told |
| 0.20 the timeline works like an editor | `docs/qa-m16.md` and `qa-m17.md` are superseded by the XCUITest journeys J3a–J3e and J8 (`MarkerUITests`, `TrimUITests`, `SplitUITests`, `DataEditingUITests`, `TimelineUITests`, `SyncUITests`); model: `MarkerTests`, `VideoSplitTests`, `SessionTrimTests`, `LapNavigationTests` | A split makes a trimmed first half, a second input, a hidden second object and a segment that swaps them; the sync panel stays under the preview |
| 0.21 knowing the track | `SectorLayoutTests`, `SectorTimesTests`, `SectorSessionBuilderTests`, `CornerDetectorTests` (12 corners on Sonoma), `CircuitCatalogTests`, `StartFinishFinderTests`, `TrackExtentTests`, `TrackMapDisplayTests` goldens, `SectorPanelTests`; `LapUITests`, the sector-panel journey in `ObjectEditingUITests`; `onboard probe` prints the circuit match, the sector table and `--corners` | The start/finish suggestion lands on the line the logger used; the pit lane drops off the map; sector deltas that round to 0.00 draw in the text colour |
| 0.21.x units | `SpeedUnitInheritanceTests`, `RecordedSpeedUnitTests` (a kph file through `SessionBuilder` answers kph, not the canonical m/s), `GraphSeriesScaleTests` | A new object shows "Automatic" and says what that resolves to; throttle and brake pressure share one graph legibly |
| 0.22 attributes and units | `AttributeMappingTests`, `DisplayUnitTests`, `SpeedUnitInheritanceTests`, `ScaleFittingTests`, `GraphSeriesScaleTests`, `RCZTests`, `VBOUnitTests`, `ImportReportTests`; `AttributeMappingUITests`, `ImportReportUITests` | A channel mapped once is read that way in every file afterwards; units convert for display only |
| 0.23 mapping scope | `AttributeMappingScopeTests`, `AttributeFilterTests`, `ChannelPickerTitleTests`, `GlobalMappingReloadTests`, `MappedChannelAliasTests` | A global mapping reaches an open project without reopening it |
| 0.24 your own details, and the editor | `ProjectDetailsTests`, `SessionDetailsTests`, `TemplateLibraryTests`, `TemplateThumbnailTests`, `TypefaceTests`, `TypefaceModelTests`, `LockAndGroupTests`, `BarOrientationTests`, `DiagnosticsTests`; `DetailsUITests`, `FontUITests`, `TemplateLibraryUITests`, `GroupLockUITests`, `ActivityUITests`, `DiagnosticsUITests`, `AccessibilityUITests` | A title card fills in from the data file; a locked object lets clicks through; a template shows its picture |
| 0.25 sharing the result | `LapExportsTests`, `VerticalClipTests`, `StatCardTests`, `SessionStatsTests`; `ExportLapsUITests`, `VerticalClipUITests`, `UndoUITests` | Every lap writes its own file; a lap exports as a 1080 × 1920 video with the stat card |
| 0.26 analysis | `LapTimeWarpTests`, `ComparedLapTrackTests` (AVFoundation's own time mapping of the retimed track), `CompareLapsLayoutTests`, `GraphPlayheadMigrationTests`, the graph goldens (`graph-*-middle-*`, `graph-gg-8s`); `CompareLapsUITests` | Two laps reach every corner together; old graphs still draw at the right edge |
| Stabilisation (#140) | `OrientationTests` (synthetic MP4 with CORI/IORI and a settings block), `StabilisationTests` (a shake is cancelled while a turn is followed; the compositor moves the frame the right way), `PictureMotionTests` (a jittering video is measured and its steadied frames stand still), `GyroflowTests`, `StabilisationSettingsTests`; `StabilisationUITests`. Local only: `StabilisationSampleTests` with `ONBOARD_SAMPLES_DIR` (the real helmet clip must shake under 70 % as much), `gyroflowKeepsTheTimingOfTheRecording` with Gyroflow installed and `ONBOARD_GYROFLOW_CLIP` set to a short GoPro clip | A helmet clip steadies with each method; sync and telemetry are unchanged; a missing Gyroflow copy shows the recording |
| M18 native RaceRender objects | `docs/qa-m18.md`; `IndicatorPanelTests` (ABS light off/on goldens, hold time, timing panel golden, text-data zones), `SpeedDeltaTests`, `IndicatorParamsTests` (channel/threshold suggestions, template adaptation, panel decode defaults), `ReferenceLapTests` (best vs previous lap) | The ABS light lights amber when the channel crosses its level; the timing panel shows best/previous/current and both delta lanes; water/oil readouts turn amber/red at their thresholds |

## Release smoke test

Before tagging: check the nightly is green (it built the bundle, ran the render and read a file
with the packed command-line tool), then
`Scripts/release.sh`, install the DMG, launch the app, check "Check for Updates…" opens the
Sparkle dialog, and run the current milestone's QA script.

## After a release: the new-user review

A release that adds features (`vX.Y.0`) is then used as someone who has never seen the app would
use it — the published download, only the documentation a user is given, and real track days — and
what gets in the way is filed against the app and against the guide. Pushing the tag opens the
issue that tracks it (`.github/workflows/new-user-review.yml`); `/new-user-review <version>` in
Claude Code runs it, on a copy made by `Scripts/review-copy.sh` that starts as a first launch and
leaves the real Logbook and settings alone. The process is [new-user-review.md](new-user-review.md),
what it holds the app to is [ux-checklist.md](ux-checklist.md), and the reports are in
[reviews/](reviews/README.md). It is not a substitute for the tests or the smoke test: it asks
whether the app can be learnt, not whether it is correct.
