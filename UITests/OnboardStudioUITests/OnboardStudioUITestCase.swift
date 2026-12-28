import XCTest

/// Shared launch and navigation helpers for the journey tests. The app runs with the Testing menu
/// (fixture files instead of open panels) and with state restoration off, so every test starts
/// from a fresh Untitled document.
/// Base class for the XCUITest journeys.
///
/// CI shards these across five runners **by test class** (`.github/workflows/ci.yml`), balanced
/// by measured time, so a new class names its shard in a `// ci-shard: N` line or it will never run there.
/// `Scripts/ui-tests.sh` runs the lot locally and is unaffected.
class OnboardStudioUITestCase: XCTestCase {
    private var launched: XCUIApplication?
    /// The app under test; `launch()` must have run.
    var app: XCUIApplication {
        guard let launched else { fatalError("launch() must run before the app is used") }
        return launched
    }

    /// Longer waits on CI runners, which are several times slower than a laptop.
    static let timeout: TimeInterval = ProcessInfo.processInfo.environment["CI"] == nil ? 10 : 30

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        launched?.terminate()
        launched = nil
    }

    /// Launches the app on an empty document. `tourSeen: false` shows the first-run tour;
    /// `restoresState` brings back the windows of the last run, as a relaunch after a crash does;
    /// `expectsWindow: false` for a launch that restores whatever another test left, which may be
    /// no window at all (#825).
    @discardableResult
    func launch(
        tourSeen: Bool = true, logbook: Bool = false, restoresState: Bool = false, extraArguments: [String] = [],
        environment: [String: String] = [:], expectsWindow: Bool = true
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", restoresState ? "NO" : "YES",
            "-NSShowAppCentricOpenPanelInsteadOfUntitledFile", "NO",
            "-uiTesting", "YES",
            // Sparkle's first-launch "Check for updates automatically?" prompt would take key status.
            "-SUEnableAutomaticChecks", "NO", "-SUHasLaunchedBefore", "YES",
            // Most journeys start on a blank project; the launch tests ask for the Logbook (#395).
            "-skipLogbook", logbook ? "NO" : "YES", "-openLogbookAtLaunch", "YES",
            // A test that hid the inspector (#280) must not leave it hidden for the next one.
            "-showInspector", "YES",
            // Nor one that made a blank project from a session leave the next one's New Video
            // without its layout: the Logbook remembers the last template chosen (#394, #449).
            "-logbook.projectTemplate", "Classic Dash",
            // GPS is rated against the default thresholds, whatever this Mac's Settings say (#555).
            "-gpsThresholds", "",
            // No weather is looked up and no offer for it stands in the way, but in the weather's
            // own journey (#560); there the app answers itself, and nothing is sent.
            "-lookUpWeather", "NO", "-weatherOfferAnswered", "YES",
            // Nor an aerial photo of a circuit, but in the photo's own journey (#918), the same way.
            "-fetchAerialPhotos", "NO", "-replayShowsPhoto", "YES",
            // The air in Celsius and distances in kilometres, whatever region the runner is in:
            // with nothing chosen they follow it (#651), and a test reads what it typed.
            "-temperatureUnit", "C", "-distanceUnit", "km",
        ]
        // The test's own arguments last, so that they override these.
        app.launchArguments += Self.firstRunArguments(tourSeen: tourSeen) + extraArguments
        app.launchEnvironment["ONBOARD_FIXTURES"] = Self.fixtures.path
        app.launchEnvironment["ONBOARD_TEST_EXPORT_DIR"] = Self.exportDirectory.path
        app.launchEnvironment.merge(environment) { _, new in new }
        // A fresh, empty set of the user's own templates for every launch (#44).
        let templates = FileManager.default.temporaryDirectory.appending(
            path: "onboard-uitests-templates-\(UUID().uuidString)", directoryHint: .isDirectory)
        app.launchEnvironment["ONBOARD_TEST_TEMPLATES_DIR"] = templates.path
        // And an empty logbook, so a track day added by a test never reaches the real one (#346).
        // A test that opens the app twice on one logbook names the folder itself (#701).
        app.launchEnvironment["ONBOARD_TEST_LOGBOOK_DIR"] =
            environment["ONBOARD_TEST_LOGBOOK_DIR"]
            ?? FileManager.default.temporaryDirectory.appending(path: "onboard-uitests-logbook-\(UUID().uuidString)")
            .path
        // And no circuits: a plan a test makes never reaches the real ones, and theirs never
        // change what a test sees (#458).
        app.launchEnvironment["ONBOARD_TEST_TRACKS_DIR"] =
            FileManager.default.temporaryDirectory.appending(path: "onboard-uitests-tracks-\(UUID().uuidString)").path
        // And no aerial photos (#918), nor is anything asked of Apple Maps (#919).
        app.launchEnvironment["ONBOARD_TEST_AERIAL_DIR"] =
            FileManager.default.temporaryDirectory.appending(path: "onboard-uitests-aerial-\(UUID().uuidString)").path
        app.launchEnvironment["ONBOARD_TEST_MAPS_DIR"] =
            FileManager.default.temporaryDirectory.appending(path: "onboard-uitests-maps-\(UUID().uuidString)").path
        // And no measurement of the picture's motion left by an earlier run (#288).
        app.launchEnvironment["ONBOARD_TEST_MOTION_DIR"] =
            FileManager.default.temporaryDirectory.appending(path: "onboard-uitests-motion-\(UUID().uuidString)").path
        app.launch()  // the app activates itself when the editor appears (UITestSupport.editorAppeared)
        launched = app
        guard expectsWindow else { return app }
        XCTAssertTrue(
            app.windows.firstMatch.waitForExistence(timeout: Self.timeout), "No window: \(app.debugDescription)")
        return app
    }

    /// `Tests/Fixtures` in the checkout the tests were built from.
    static let fixtures: URL = {
        if let path = ProcessInfo.processInfo.environment["ONBOARD_FIXTURES"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Tests/Fixtures", directoryHint: .isDirectory)
    }()

    /// Where the export sheet writes during tests (the runner's environment or a temp folder).
    static let exportDirectory: URL = {
        if let path = ProcessInfo.processInfo.environment["ONBOARD_TEST_EXPORT_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let url = FileManager.default.temporaryDirectory.appending(
            path: "onboard-uitests", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    // MARK: - Menus

    /// Clicks `item` in the top-level `menu` (e.g. `menu("Video", "Delete Selected Object")`).
    func menu(_ menu: String, _ item: String) {
        let bar = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(bar.waitForExistence(timeout: Self.timeout), "No \(menu) menu")
        bar.click()
        // The first: an open window is also listed at the Window menu's foot under its name (#758).
        let entry = bar.menus.menuItems[item].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No \(menu) ▸ \(item)")
        entry.click()
    }

    func testing(_ item: String) { menu("Testing", item) }

    /// An item of a submenu of the Testing menu, which is as tall as a CI runner's screen allows:
    /// `testing("More Fixtures", "Add Fixture Image")`.
    func testing(_ submenu: String, _ item: String) { menu("Testing", submenu, item) }

    /// Clicks `item` in a toolbar menu button's menu (the menu bar holds items with the same
    /// titles, so the query is scoped to the button).
    func toolbarMenu(_ identifier: String, _ item: String) {
        let button = app.menuButtons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No toolbar menu \(identifier)")
        button.click()
        let entry = button.menus.menuItems[item]
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No \(identifier) ▸ \(item)")
        entry.click()
    }

    /// A menu, in a toolbar or a view, is called `name` by every name it has: macOS 26 gives it as
    /// the label, macOS 27 as the title (#509). A rebuilt menu was called by its symbol in one of
    /// them — "Share", "Go Down" — which is what some assistive tools read (#691, #769).
    func expectMenu(_ identifier: String, isNamed name: String) {
        let menu = app.menuButtons[identifier]
        XCTAssertTrue(menu.waitForExistence(timeout: Self.timeout), "No menu \(identifier)")
        let names = [menu.label, menu.title].filter { !$0.isEmpty }
        XCTAssertFalse(names.isEmpty, "\(identifier) has no name")
        XCTAssertEqual(
            Set(names), [name], "\(identifier): label “\(menu.label)”, title “\(menu.title)”")
    }

    /// A control is read out as `name` and nothing more. One with a hidden label of its own beside
    /// its `.accessibilityLabel` is named by both: "Opacity, Opacity" (#1028).
    func expect(_ control: XCUIElement, isNamedOnce name: String) {
        XCTAssertTrue(control.waitForExistence(timeout: Self.timeout), "Nothing to be called \(name)")
        XCTAssertEqual(control.label.isEmpty ? control.title : control.label, name, "Not named once")
    }

    /// Opens a disclosure of a form. Only its chevron does, as for the app's others in a form, and the element is as
    /// wide as the row's inset, the chevron and the word together: a click on its middle lands on the word. Where
    /// the chevron is not at the first of these places, a click there does nothing either.
    @MainActor
    func open(_ disclosure: XCUIElement) {
        func isOpen() -> Bool { "\(disclosure.value ?? "")" == "1" }
        let leading = disclosure.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        for inset in [26.0, 18, 10] where !isOpen() {
            leading.withOffset(CGVector(dx: inset, dy: 0)).click()
            let deadline = Date().addingTimeInterval(Self.timeout / 2)
            while !isOpen(), Date() < deadline { usleep(200_000) }
        }
        XCTAssertTrue(
            isOpen(), "\(disclosure.label) did not open: \(disclosure.value ?? "no value") at \(disclosure.frame)")
    }

    /// Chooses an item in a pop-up found by identifier rather than by the value it happens to
    /// show, which `choose(_:inPopUpShowing:)` needs and a table of near-identical pop-ups cannot
    /// give. An item may say more after its name, as the Coaching window's laps do once they are
    /// read ("Lap 2 — 0:44.60 — possibly traffic", #554): `item` then matches its beginning.
    func choosePopUpItem(_ item: String, in popUp: XCUIElement) {
        XCTAssertTrue(popUp.waitForExistence(timeout: Self.timeout), "No pop-up to choose “\(item)” in")
        reveal(popUp)
        popUp.click()
        let named = NSPredicate(format: "title == %@ OR title BEGINSWITH %@", item, item + " — ")
        let entry = popUp.menus.menuItems.matching(named).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No pop-up item “\(item)”")
        entry.click()
    }

    /// Chooses `item` in the pop-up button whose current value is `value`.
    func choose(_ item: String, inPopUpShowing value: String) {
        let popUp = app.popUpButtons.matching(NSPredicate(format: "value == %@", value)).firstMatch
        XCTAssertTrue(popUp.waitForExistence(timeout: Self.timeout), "No pop-up showing “\(value)”")
        reveal(popUp)
        popUp.click()
        let format = "title BEGINSWITH %@ OR label BEGINSWITH %@"
        var entry = popUp.menus.menuItems.matching(NSPredicate(format: format, item, item)).firstMatch
        if !entry.waitForExistence(timeout: 2) {
            // Pop-ups inside sheets open their menu as a separate window.
            entry = app.menuItems.matching(NSPredicate(format: format, item, item)).firstMatch
        }
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No pop-up item “\(item)”")
        entry.click()
    }

    /// The first two items of the Edit menu — Undo and Redo — as they read with the menu open.
    @MainActor
    func undoRedoTitles() -> (undo: String, redo: String) {
        let edit = app.menuBarItems["Edit"]
        edit.click()
        let items = edit.menus.firstMatch.menuItems
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: Self.timeout), "The Edit menu did not open")
        let titles = (items.element(boundBy: 0).title, items.element(boundBy: 1).title)
        app.typeKey(.escape, modifierFlags: [])
        return titles
    }

    // MARK: - Fixtures through the Testing menu

    func addFixtureVideo() {
        testing("Add Fixture Video")
        XCTAssertTrue(sidebarInput("test-3s").waitForExistence(timeout: Self.timeout), "Video not listed")
    }

    func addFixtureData() {
        testing("Add Fixture Data (RaceRender)")
        XCTAssertTrue(sidebarInput("racerender-basic").waitForExistence(timeout: Self.timeout), "Data not listed")
    }

    /// The answers to the Add Sessions sheet's question about files that are not from the chosen
    /// day (#456), by the identifiers of their buttons.
    enum StrayAnswer: String {
        case thisDay = "trackday.strays.thisDay"
        case ownDays = "trackday.strays.ownDays"
    }

    /// Sees Add Fixture Sessions to Selected Day through. The fixtures are dated all over the
    /// calendar, so the sheet stops and asks where the ones that are not the day's go (#456);
    /// answered, it sums up, and Done closes it. Returns the summary.
    @discardableResult
    func finishAddingToDay(_ answer: StrayAnswer, file: StaticString = #filePath, line: UInt = #line) -> String {
        let question = app.staticTexts["trackday.strays.question"]
        XCTAssertTrue(
            question.waitForExistence(timeout: Self.timeout * 3), "The sheet did not ask about files of other days",
            file: file, line: line)
        app.buttons[answer.rawValue].click()
        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "No summary", file: file, line: line)
        let said = text(of: summary)
        app.buttons["trackday.done"].click()
        return said
    }

    // MARK: - Elements

    func sidebarInput(_ label: String) -> XCUIElement { app.staticTexts["input.\(label)"] }

    /// The Coaching window's every-corner view: the window opens on the walkthrough (#458).
    @MainActor
    func showAllCorners(file: StaticString = #filePath, line: UInt = #line) {
        let segment = app.radioButtons["All Corners"]
        let button = app.buttons["All Corners"]
        if segment.waitForExistence(timeout: Self.timeout * 2) {
            segment.click()
        } else {
            XCTAssertTrue(button.exists, "No All Corners in the Coaching window", file: file, line: line)
            button.click()
        }
    }

    /// The project windows, whatever they are called: a project made from a session is named
    /// after it, not "Untitled" (#481).
    var projectWindows: XCUIElementQuery { app.windows.containing(.button, identifier: "toolbar.addVideo") }
    func sidebarObject(_ label: String) -> XCUIElement { app.staticTexts["object.\(label)"] }

    /// New Video in a session's detail in the Logbook. It is a split button (#448), which the
    /// tests see as a pop-up button holding the button that makes the project and the arrow that
    /// offers the templates.
    var sessionNewProject: XCUIElement { app.popUpButtons["logbook.open"] }

    /// Presses the button of a split button, to the left of its arrow.
    func pressSplitButton(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click()
    }
    var statusLine: XCUIElement { app.staticTexts["status.message"] }
    var transportTime: XCUIElement { app.staticTexts["transport.time"] }

    /// Waits until the status line contains `text`.
    func expectStatus(containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: statusLine)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(
            result, .completed, "Status line never said “\(text)”; last: \(statusLine.value ?? "nil")",
            file: file, line: line)
    }

    /// Waits until the element's value or label equals `text`.
    func expect(_ element: XCUIElement, toRead text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "value == %@ OR label == %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(result, .completed, "Expected “\(text)”, got \(element.value ?? "nil")", file: file, line: line)
    }

    /// Does `action` — something that is safe to do twice — until `element` matches `predicate`,
    /// at most `attempts` times, waiting `each` seconds after each. A click or key press the runner
    /// drops (a key window lost, a menu that opened late) is done again instead of costing the
    /// whole wait (#308); one that keeps failing still fails, with the element's last value.
    func repeatUntil(
        _ element: XCUIElement, matches predicate: NSPredicate, attempts: Int = 4, each: TimeInterval = 5,
        _ what: String, file: StaticString = #filePath, line: UInt = #line, action: () -> Void
    ) {
        var done = false
        for _ in 0..<attempts where !done {
            action()
            let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
            done = XCTWaiter().wait(for: [expectation], timeout: each) == .completed
        }
        XCTAssertTrue(done, "\(what): got \(element.value ?? "nil") after \(attempts) tries", file: file, line: line)
    }

    /// Waits until the element's value or label contains `text`, for readouts that carry a number
    /// alongside their wording.
    func expect(_ element: XCUIElement, toContain text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(
            result, .completed, "Expected something containing “\(text)”, got \(element.value ?? "nil")",
            file: file, line: line)
    }

    func text(of element: XCUIElement) -> String {
        (element.value as? String) ?? element.label
    }
}

extension OnboardStudioUITestCase {
    /// Scrolls until `element` can be clicked (forms in sheets and the inspector are longer than
    /// their window).
    ///
    /// The nearest scroll view first, which is what most callers need. Failing that, every scroll
    /// view in the app: an element in a *different window* — the attribute table has its own —
    /// is not in the first window's scroll view at all, and a lazy list leaves an off-screen row
    /// with no frame to compare against, so `isHittable` is the only honest test.
    func reveal(_ element: XCUIElement) {
        let sheet = app.sheets.firstMatch
        let container = sheet.exists ? sheet : app.windows.firstMatch
        // The scroll view the element lies across, the tallest if several do. The window's first is
        // the editor's sidebar, and scrolling it never brought an inspector control into view: on
        // CI's 768-point screen a pop-up stayed below the window's edge and the click missed (#528).
        let midX = element.frame.midX
        let nearest =
            container.scrollViews.allElementsBoundByIndex
            .filter { $0.frame.minX <= midX && midX <= $0.frame.maxX }
            .max { $0.frame.height < $1.frame.height } ?? container.scrollViews.firstMatch
        if nearest.exists { scroll(nearest, toShow: element) }
        guard !element.isHittable else { return }
        for scrollView in app.scrollViews.allElementsBoundByIndex {
            if scrollView.isHittable { movePointer(onto: scrollView, "a scroll view") }
            for _ in 0..<12 {
                if element.isHittable { return }
                scrollView.scroll(byDeltaX: 0, deltaY: -80)
            }
            for _ in 0..<12 {
                if element.isHittable { return }
                scrollView.scroll(byDeltaX: 0, deltaY: 80)
            }
        }
    }

    /// Scrolls `scrollView` until `element` lies wholly inside it, clear of its edges, for as long
    /// as each scroll still moves the element. A fixed number of scrolls fell short: how far one
    /// travels varies from run to run, and on CI's short screen the inspector's Stabilisation pop-up
    /// was sometimes left across the window's bottom edge, where a click opens nothing (#538).
    /// Stops when two scrolls in a row move nothing — the end of the content, or an element that is
    /// not in this scroll view at all. A scroll goes where the pointer is, so it waits for the
    /// pointer to reach the scroll view first: two scrolls sent while it was still crossing the
    /// preview moved nothing, and were taken for the end of the content (#883). A scroll that has not
    /// moved the element yet is given a second to: two read too soon were taken for the end as well,
    /// with the element still 1,500 points further down (#934).
    private func scroll(_ scrollView: XCUIElement, toShow element: XCUIElement) {
        var last = element.frame
        var stalls = 0
        for _ in 0..<40 {
            let view = scrollView.frame.insetBy(dx: 0, dy: 8)
            let frame = element.frame
            // Up and down only, as the scroll goes; something taller than the view is shown when its
            // middle is.
            let shown =
                frame.height <= view.height
                ? view.minY <= frame.minY && frame.maxY <= view.maxY
                : view.minY <= frame.midY && frame.midY <= view.maxY
            if shown { return }
            movePointer(onto: scrollView, "the scroll view")
            scrollView.scroll(byDeltaX: 0, deltaY: frame.midY < view.midY ? 120 : -120)
            let arrival = Date(timeIntervalSinceNow: 1)
            var now = element.frame
            while now == last, Date() < arrival {
                usleep(100_000)
                now = element.frame
            }
            stalls = now == last ? stalls + 1 : 0
            if stalls == 2 { return }
            last = now
        }
    }
}

extension OnboardStudioUITestCase {
    /// Each window's tour seen unless asked for (#452). Getting Started is not pinned here: the app
    /// resets it under test (`UITestSupport.resetGettingStarted`), so that Hide can be tested.
    static func firstRunArguments(tourSeen: Bool) -> [String] {
        let seen = tourSeen ? "YES" : "NO"
        return ["-tourSeen", seen, "-logbookTourSeen", seen]
    }
}

extension OnboardStudioUITestCase {
    /// Clicks `item` in the `submenu` of a toolbar menu button's menu: Add Object ▸ Light ▸ ABS.
    func toolbarMenu(_ identifier: String, _ submenu: String, _ item: String) {
        let button = app.menuButtons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No toolbar menu \(identifier)")
        button.click()
        let sub = button.menus.menuItems[submenu]
        XCTAssertTrue(sub.waitForExistence(timeout: Self.timeout), "No \(identifier) ▸ \(submenu)")
        sub.hover()
        let entry = sub.menus.menuItems[item]
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No \(identifier) ▸ \(submenu) ▸ \(item)")
        entry.click()
    }
}

extension OnboardStudioUITestCase {
    /// Scrolls the pop-up showing `value` up its inspector, so that its menu has the screen below it.
    ///
    /// A pop-up's menu opens with the item chosen over the button and the rest beneath. At the foot
    /// of CI's 768-point screen that menu is cut off and scrolls, and a click on an item past its
    /// fold chose a neighbour: Heading for Speed (#738). `choose` reveals a pop-up only as far as its
    /// scroll view's edge, which is where the menu has least room; call this first for a long menu.
    func liftPopUp(showing value: String) {
        let popUp = app.popUpButtons.matching(NSPredicate(format: "value == %@", value)).firstMatch
        XCTAssertTrue(popUp.waitForExistence(timeout: Self.timeout), "No pop-up showing “\(value)”")
        let midX = popUp.frame.midX
        let around = app.windows.firstMatch.scrollViews.allElementsBoundByIndex
            .filter { $0.frame.minX <= midX && midX <= $0.frame.maxX }
            .max { $0.frame.height < $1.frame.height }
        guard let scrollView = around else { return }
        var last = popUp.frame
        var stalls = 0
        for _ in 0..<12 {
            let view = scrollView.frame
            // A third of the way down leaves a step short of the top edge, so it is never scrolled
            // out of sight.
            if popUp.frame.midY <= view.minY + view.height / 3 { return }
            scrollView.scroll(byDeltaX: 0, deltaY: -120)
            stalls = popUp.frame == last ? stalls + 1 : 0
            if stalls == 2 { return }
            last = popUp.frame
        }
    }
}

extension OnboardStudioUITestCase {
    /// A segment of a toolbar's picker, by its words: a radio button to one macOS and a button to
    /// another, as `showAllCorners` found.
    func segment(_ title: String) -> XCUIElement {
        let radio = app.radioButtons[title].firstMatch
        return radio.exists ? radio : app.buttons[title].firstMatch
    }

    /// Holds a toolbar control to its place straight after `anchor`, its picker or neighbour.
    ///
    /// A button or menu that a flexible space pushes to a toolbar's far end gets no hover, and so
    /// shows no help tag (#733, `.claude/rules/appui.md`). No test can see a help tag; a control's
    /// place is what a test can hold it to.
    func expect(
        _ control: XCUIElement, isBeside anchor: XCUIElement, _ name: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(control.waitForExistence(timeout: Self.timeout), "No \(name)", file: file, line: line)
        XCTAssertTrue(anchor.exists, "Nothing to find \(name) beside", file: file, line: line)
        let gap = control.frame.minX - anchor.frame.maxX
        XCTAssertTrue(
            (0..<80).contains(gap), "\(name) is \(Int(gap)) points from its neighbour: at the toolbar's far end?",
            file: file, line: line)
    }
}
