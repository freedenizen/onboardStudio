---
paths:
  - "UITests/**/*.swift"
  - "Sources/OnboardStudioApp/**/*.swift"
  - "project.yml"
---

# App UI and XCUITest

Run with `Scripts/ui-tests.sh [Class[/test]]` (it wraps `xcodebuild` in `caffeinate -dis`).
One test class per journey in `docs/journeys/` (one file each). A new class names its CI shard in
a `// ci-shard: N` line above its declaration (above its doc comment); put it on the shard with the
least test time. A shard carries about 50 minutes of tests and gets 90, and there are five because
that is all the macOS runners the account has at once (#727, #1032, #1109). A shard past 75% of its
limit warns, **UI shard near its limit**, on the run's summary page: level the shards or raise
`LIMIT_MINUTES` in `ui-shard-run.yml` then, before one runs out. CI job **UI tests** uploads the
`.xcresult` on failure, and when a test passed only on its retry (#847) — read it with
`xcrun xcresulttool export attachments`.
Local run ≈ 5 min for 13 tests.

## Target configuration
- The test bundle needs `ENABLE_HARDENED_RUNTIME: NO` (the base setting is YES, which fails with a
  "different Team IDs" dlopen error).
- The test bundle must **not** use `SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor` (XCTestCase inits).
  Annotate test methods `@MainActor` instead, and hold the app under test in an optional property,
  not an implicitly-unwrapped one (SwiftLint).
- The shell's environment does **not** reach the test runner: `xcodebuild` forwards only
  `TEST_RUNNER_`-prefixed variables, which is why CI exports `TEST_RUNNER_CI=true` for
  `environment["CI"]` to work in a test.
- Scheme environment variables reach the **test runner only**. Anything the app needs goes through
  `app.launchEnvironment`. The fixtures path is derived from `#filePath` → `Tests/Fixtures`.
- Launch arguments: `-ApplePersistenceIgnoreState YES`
  `-NSShowAppCentricOpenPanelInsteadOfUntitledFile NO -tourSeen YES -uiTesting YES`
  `-skipLogbook YES -SUEnableAutomaticChecks NO -SUHasLaunchedBefore YES`.
  Launch-argument booleans arrive as **strings** — read them with `bool(forKey:)`, never `as? Bool`.
- `-uiTesting YES` adds the **Testing** menu (`UITestCommands.swift`) that installs fixture files,
  because open panels cannot be scripted; `ONBOARD_TEST_EXPORT_DIR` makes the export sheet skip
  the save panel. The fixture project is copied to a per-launch temp folder so ⌘S never touches
  the checkout.
- **A menu of the Testing menu shows at most 27 rows on CI's screen**, and a click on a row past them does
  nothing: the test that wanted it fails as if the app were at fault (#655, #1106). A new row goes in the
  submenu of `UITestCommands.swift` it belongs to, and is chosen with `testing("…")`, which finds the submenu
  by itself, so a title is given once. `Scripts/check-testing-menu.sh` (Lint (fast) and the pre-commit hook)
  allows 24 rows a menu and prints the room left; over that, start another submenu. No submenu inside a submenu.
- Base class `OnboardStudioUITestCase` provides `launch()`, `menu(_:_:)`, `menu(_:_:_:)`,
  `toolbarMenu`, `expectMenu(_:isNamed:)`, `choose(_:inPopUpShowing:)`, `reveal`, `movePointer`,
  `expectKeyboardFocus(in:)`, `expectStatus`, `repeatUntil` (redo a click or key that is safe to repeat until the element shows it — for input the runner drops, #308),
  `sidebarInput`/`sidebarObject`. Use these rather than raw queries.

## Query pitfalls
- Menu-bar items are always in the AX tree, so `app.menuItems["Speedometer"]` is ambiguous with
  toolbar and pop-up menus. **Scope every query**: `menuBarItems[m].menus.menuItems[i]`,
  `menuButton.menus.menuItems`, `popUp.menus.menuItems`; a sheet's pop-ups fall back to
  `app.menuItems`.
- Elements below a sheet's or inspector's scroll area get clicked at their off-screen frame and
  nothing happens — `reveal` them first. On CI's screen the editor's inspector ends a title bar
  higher than it did before #732, so a control that was just inside it is now just outside (#738).
- A pop-up at the foot of the screen opens a menu that is cut off and scrolls, and a click on an
  item past its fold chooses a neighbour (Heading for Speed, #738). `choose` reveals a pop-up only
  as far as the inspector's edge; call `liftPopUp(showing:)` first for a long menu low down.
- No test can see a help tag, and a toolbar button at the far end shows none (`appui.md`):
  `expect(_:isBeside:_:)` holds a toolbar control to its place beside its picker (#733).
- `.accessibilityIdentifier` on an HStack row leaks onto every child. Put it on the `Text`
  (objects) or use `.accessibilityElement(children: .combine)` (inputs).
- Identifier conventions: `toolbar.*`, `transport.*`, `object.<label>`, `input.<label>`, `tour.*`,
  `export.*`, `sync.*`, `status.message`, `preview.object.<label>`. Text controls are found by title.
- **An identifier is for tests; a label is for people.** Every icon-only control and status glyph
  gets `.accessibilityLabel` (title case, what it does: "Move Up", "Remove Tyres") *and* `.help`
  (sentence case, with the shortcut: "Export the finished video (⌘E)"); decorative images get
  `.accessibilityHidden(true)`. `AccessibilityUITests` runs Apple's audit for element descriptions
  (on CI too) and for contrast in both appearances (locally only: on CI's runners the forced-light
  pass flags labels that pass on a Mac) and fails on either — XCUITest cannot read help tags,
  so those are checked in review.
- `XCUIElement` cannot read a help tag, and the Touch Bar duplicates a dialog's buttons: scope a
  dialog button to `app.windows.buttons[…]`. Context menus share titles with menu-bar items
  (File ▸ Rename…); click the one that `isHittable`.
- `NSLog` truncates `app.debugDescription` — attach it with `XCTAttachment`.

## Runner and environment
- GitHub macOS runners have a 1024×768 screen (usable height ≈ 674 with the Dock). SwiftUI
  `.inspector` adds 2× its ideal width to the window minimum, so the editor uses an `HSplitView`
  with the inspector at `minWidth: 280, idealWidth: 300, maxWidth: 460` and the editor pane at
  `minWidth: 700` + `layoutPriority(1)` (window minimum ≈ 980). Measure minimums with AppleScript
  `set size of window 1 to {500, 500}` then read `size`.
- **Window frames live in the real preferences** (`NSWindow Frame logbook`, …): a test that
  resizes a window narrows the next test's window and the Mac's own. Widen it back in an
  `addTeardownBlock` (`LogbookColumnsUITests.widen(by:)`), which runs even when the test fails.
- `UITestSupport.editorAppeared` activates the app, fits windows to the screen and remembers the
  last editor as a `FocusedValue` fallback (Sparkle's first-launch panel used to steal key window).
- **"Application … does not have a process ID", then a retry that hangs** is the CI runner's
  WindowServer deadlocked in Apple's paravirtualized GPU driver (#588): the spindump XCTest takes
  shows the app blocked in `NSApplication init` waiting on WindowServer. Nothing on that runner
  recovers. `Scripts/windowserver-watchdog.sh` stops the shard within about three minutes and
  `ui-shard.yml` runs it again at once on a fresh runner (`… / fresh runner / tests`, #729); if
  that one hangs too, `rerun-runner-hang.yml` reruns the failed jobs once. Do not debug the test.
- **On CI the pointer arrives seconds after it is sent.** The recordings show it gliding across
  the screen, and XCUITest does not wait for it. A click still lands, because it carries its
  own point. But a scroll goes to whatever is under the pointer, a submenu closes under a
  pointer crossing its parent's rows, and a key typed straight after a click can beat the focus.
  The fix is to wait for the state: `movePointer(onto:)` / `movePointer(to:into:)` before a
  scroll or a hover the next step depends on (`reveal` and `menu(_:_:_:)` already do), and
  `expectKeyboardFocus(in:)` between a click and the keys meant for what was clicked
  (#883–#885).
- **"Timed out while enabling automation mode" / "Failed to activate application" means the
  display is asleep** (displaysleep is 120 s; check `ioreg -c IOHIDSystem` `HIDIdleTime`). After a
  wake, 1Password's SSH agent also refuses signing until unlocked.

## macOS 27, which CI runs and this Mac may not
CI runs on the `xcode-27` image (macOS 27) since #507; a test that passes on macOS 26 can still
fail there. Measured on #509:
- **Drag with `click(forDuration:thenDragTo:)`**, the mouse call. `press(forDuration:thenDragTo:)`
  is XCUICoordinate's touch call: it works on macOS 26, and on macOS 27 leaves `mouseDragged`
  handlers, split-view dividers and List rows where they were. SwiftLint's
  `touch_press_in_ui_tests` rule rejects `.press(` under UITests.
- A toolbar menu's name is its `label` on macOS 26 and its `title` on macOS 27, with the label
  empty. Read `label.isEmpty ? title : label`.
- The status line and other selectable text read their old words until `SelectableText` (see
  `appui.md`); a test that waits on a message that the screen already shows is that.
- A row click leaves keyboard focus where it was: a test that types after clicking a row depends
  on the app moving focus, as the Logbook does.
- The xcresult of a failed shard holds a screen recording of each failed test — look at it
  before reasoning about lag: `xcrun xcresulttool export attachments --path X.xcresult
  --output-path out`, then the `Screen Recording` entries in `out/manifest.json`. A shard that
  ran out of time leaves the bundle unfinished, and its recordings are among the files in `Data/`.

## SwiftUI notes
- `CommandMenu("View")` creates a duplicate View menu — use `CommandGroup(after: .toolbar)`.
- Help-menu actions needing the front window must live in the `Commands` struct that holds
  `@FocusedValue(\.editor)`.
- A SwiftUI `.overlay` does not dim an `NSViewRepresentable` (AVPlayerView).
- `PendingTemplate` must be set **before** `NSDocumentController.newDocument`.
- `swiftlint`'s `orphaned_doc_comment` fires when a `// swiftlint:disable:next` sits between a
  `///` doc comment and its declaration — put a plain `//` comment above the disable.
