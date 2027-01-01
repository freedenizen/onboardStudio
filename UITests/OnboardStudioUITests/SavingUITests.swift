import XCTest

// ci-shard: 1
/// J32: try an edit and walk away from it; the project file changes only when you save (#300).
final class SavingUITests: OnboardStudioUITestCase {
    /// Closing asks, and Don't Save leaves the file as it was, however long the edit sat there.
    @MainActor
    func testEditsAreNotWrittenUntilSaved() throws {
        let window = openFixtureAndHideSpeed()
        sleep(8)  // longer than the autosave delay: autosaving in place would have written it by now
        app.typeKey("w", modifierFlags: .command)
        let dontSave = window.sheets.buttons["Don’t Save"]  // AppKit's title has a typographic apostrophe
        XCTAssertTrue(dontSave.isReady(within: Self.timeout), "Closing an edited project asks to save it")
        dontSave.click()
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout))
        testing("Open Fixture Project")
        XCTAssertTrue(window.isThere(within: Self.timeout))
        XCTAssertTrue(app.buttons["Hide Speed"].isThere(within: Self.timeout), "The file was left as saved")
    }

    /// Its data relinked to another drive, a video is its session's still until that is saved, and then listed there no
    /// more (#1096).
    @MainActor
    func testAVideoRelinkedToAnotherDriveLeavesItsSessionsListOnceSaved() throws {
        launch()
        addFixtureData()
        testing("Save Project as Scratch File")
        let window = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Saved Track Day'")).firstMatch
        XCTAssertTrue(window.isThere(within: Self.timeout), "The video was not saved")
        menu("Window", "Logbook")
        let logbook = app.windows["Logbook"]
        let table = logbook.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let row = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue)
        ).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        let listed = logbook.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Saved Track Day' OR title BEGINSWITH 'Saved Track Day'")
        ).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: Self.timeout), "The session does not list its video")

        window.click()
        testing("More Fixtures", "Relink Data to Another Drive")
        expectStatus(containing: "goes with no session in the Logbook", settled: true)
        XCTAssertTrue(listed.exists, "Not saved yet, the video is off its session's list")
        // Saved as it closes: the list goes by the file, which has to have been written by then.
        app.typeKey("w", modifierFlags: .command)
        let save = window.sheets.buttons["Save"]
        XCTAssertTrue(save.isReady(within: Self.timeout), "Closing an edited video does not ask to save it")
        save.click()
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Saved, the video did not close")
        XCTAssertTrue(
            listed.waitForNonExistence(timeout: Self.timeout), "The session lists a video with nothing of it")
        XCTAssertTrue(sessionNewProject.exists, "The session is not shown any more")
    }

    /// The edits are kept aside all the same: after a crash the project comes back with them,
    /// still unsaved, in one window (#825).
    @MainActor
    func testUnsavedEditsSurviveACrash() throws {
        let scratch = crashScratch()
        openFixtureAndHideSpeed(restoresState: true, environment: scratch)
        crashAndRelaunch(logbook: false, environment: scratch)
        expectTheEditBackInOneWindow()
        // The window says it was brought back with its changes (#845).
        expectStatus(containing: "Brought back with the unsaved changes", settled: true)
        expectTheEditGoneAfterDontSave(scratch)
    }

    /// The same when the app opens on the Logbook, as it does for a user (#825).
    @MainActor
    func testUnsavedEditsSurviveACrashIntoTheLogbook() throws {
        let scratch = crashScratch()
        openFixtureAndHideSpeed(restoresState: true, environment: scratch)
        crashAndRelaunch(logbook: true, environment: scratch)
        expectTheEditBackInOneWindow()
    }

    /// A project brought back after a crash into the editor at its least size: its data is read
    /// again while the status line says it was brought back. On CI's screen the window left the
    /// screen once the file had been read, and the app stopped at its next launch (#877).
    @MainActor
    func testABroughtBackProjectIsReadInTheSmallestWindow() throws {
        let scratch = crashScratch()
        let window = openFixtureAndHideSpeed(restoresState: true, environment: scratch)
        holdAtItsSmallest(window)
        expectStillOnScreen(window, after: "The project read")
        expectToFitTheSmallestScreen(window.frame.height, "The project read")
        crashAndRelaunch(logbook: false, environment: scratch)
        XCTAssertTrue(window.isThere(within: Self.timeout), "The project reopens after the crash")
        expectStatus(containing: "Brought back with the unsaved changes", settled: true)
        expectStillOnScreen(window, after: "The project brought back and read")
    }

    /// And opening the project again once it is back — from the Logbook or the Finder — brings
    /// that window forward, with the edit, rather than opening the file as last saved (#825).
    @MainActor
    func testOpeningAProjectBackFromACrashKeepsOneWindow() throws {
        let scratch = crashScratch()
        openFixtureAndHideSpeed(restoresState: true, environment: scratch)
        crashAndRelaunch(logbook: false, environment: scratch)
        expectTheEditBackInOneWindow()
        testing("Open Fixture Project")
        expectTheEditBackInOneWindow()
    }

    /// One copy of the fixture for every launch of a crash test (`ONBOARD_TEST_SCRATCH`), and
    /// none of its windows left edited when the test ends: AppKit reopens a project that was
    /// edited at a crash at every launch that restores windows until it is saved or discarded, so
    /// a test that ended with one would leave a window of the fixture in the next one's way. The
    /// first launch restores whatever the test before left, which may be no window at all.
    @MainActor
    private func crashScratch() -> [String: String] {
        addTeardownBlock { @MainActor [weak self] in self?.discardEveryFixtureWindow() }
        return ["ONBOARD_TEST_SCRATCH": "crash-\(UUID().uuidString)"]
    }

    @MainActor
    private func discardEveryFixtureWindow() {
        let app = XCUIApplication()  // not `self.app`: the test may have failed before its launch
        guard app.state == .runningForeground || app.state == .runningBackground else { return }
        let windows = app.windows.matching(NSPredicate(format: "title == %@", "slice.onboardproj"))
        for _ in 0..<5 where windows.firstMatch.exists {
            let window = windows.firstMatch
            window.buttons[XCUIIdentifierCloseWindow].click()
            let dontSave = window.sheets.buttons["Don’t Save"]
            if dontSave.waitForExistence(timeout: Self.timeout) { dontSave.click() }
            _ = window.waitForNonExistence(timeout: Self.timeout)
        }
        // AppKit keeps the windows it will restore when the app stops being active: without the
        // project's, or the next test's first launch would restore it.
        XCUIApplication(bundleIdentifier: "com.apple.finder").activate()
        sleep(2)
    }

    /// Ends the app as a crash or a force quit does, once the autosave has kept the edit aside,
    /// and launches it again with the windows of the run it ended.
    @MainActor
    private func crashAndRelaunch(logbook: Bool, environment: [String: String]) {
        sleep(8)  // let the autosave write the edit aside
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        kill.arguments = ["-9", "-x", "OnboardStudio"]
        XCTAssertNoThrow(try kill.run())
        kill.waitUntilExit()
        // What a crash leaves to restore can be no window at all: the checks wait for their own.
        launch(logbook: logbook, restoresState: true, environment: environment, expectsWindow: false)
    }

    /// One window of the project, with the edit and marked edited: closing it asks to save. A
    /// second window of the file as last saved — Speed shown — is the fault #825 was.
    @MainActor
    private func expectTheEditBackInOneWindow() {
        let windows = app.windows.matching(NSPredicate(format: "title == %@", "slice.onboardproj"))
        let window = windows.firstMatch
        XCTAssertTrue(window.isThere(within: Self.timeout), "The project reopens after the crash")
        XCTAssertTrue(window.buttons["Show Speed"].waitForExistence(timeout: Self.timeout), "The edit came back")
        sleep(3)  // time for a second window of the project to come up
        XCTAssertEqual(windows.count, 1, "The project is open more than once: \(app.debugDescription)")
        XCTAssertFalse(windows.buttons["Hide Speed"].exists, "A window of the project lost the edit")
        window.buttons[XCUIIdentifierCloseWindow].click()
        let cancel = window.sheets.buttons["Cancel"]
        XCTAssertTrue(cancel.isReady(within: Self.timeout), "The reopened project is marked edited")
        cancel.click()
        XCTAssertTrue(window.buttons["Show Speed"].waitForExistence(timeout: Self.timeout), "Cancel kept the edit")
    }

    /// Don't Save discards the edit for good: the next launch after a crash does not bring it back.
    /// (The project itself may come back, as it was saved: AppKit restores the windows it last kept,
    /// and it last kept them before the edit.)
    @MainActor
    private func expectTheEditGoneAfterDontSave(_ environment: [String: String]) {
        let window = app.windows["slice.onboardproj"]
        window.buttons[XCUIIdentifierCloseWindow].click()
        let dontSave = window.sheets.buttons["Don’t Save"]
        XCTAssertTrue(dontSave.isReady(within: Self.timeout))
        dontSave.click()
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout))
        crashAndRelaunch(logbook: false, environment: environment)
        sleep(3)  // time for the project to be reopened, if it is
        let windows = app.windows.matching(NSPredicate(format: "title == %@", "slice.onboardproj"))
        XCTAssertFalse(windows.buttons["Show Speed"].exists, "A discarded edit came back after a crash")
    }

    /// A reopened project comes back with its playhead where it was left (#820), and moving the
    /// playhead is no edit: the window closes without asking to save, before and after.
    @MainActor
    func testAReopenedProjectsPlayheadIsWhereItWasLeft() throws {
        launch()
        let window = openFixtureWithPlayheadMoved()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Moving the playhead marked it edited")
        testing("Open Fixture Project")
        XCTAssertTrue(window.isThere(within: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: Self.movedTime, settled: true)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Putting the playhead back marked it edited")
    }

    /// The same across a quit and a launch: kept by `-keepPlayheads YES`, as the place a user left
    /// is kept; without it, a launch under the tests starts at the beginning, whatever the launch
    /// before left (a store of the tests' own, emptied at launch). Every launch opens the one copy
    /// of the fixture, which `ONBOARD_TEST_SCRATCH` names.
    @MainActor
    func testThePlayheadIsKeptAcrossAQuitAndOnlyWithinTheTests() throws {
        let scratch = ["ONBOARD_TEST_SCRATCH": "playhead-\(UUID().uuidString)"]
        launch(environment: scratch)
        _ = openFixtureWithPlayheadMoved()
        quit()

        launch(extraArguments: ["-keepPlayheads", "YES"], environment: scratch)
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.isThere(within: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: Self.movedTime, settled: true)
        quit()

        launch(environment: scratch)
        testing("Open Fixture Project")
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: "0:00.00")
    }

    /// Three frames in, at 30 frames a second.
    private static let movedTime = "0:00.10"

    /// The fixture's own clock: the blank project a launch opens has one too.
    private static func playhead(in window: XCUIElement) -> XCUIElement {
        window.staticTexts["transport.time"]
    }

    /// ⌘Q, which quits at once: nothing is edited, so nothing asks to be saved.
    @MainActor
    private func quit() {
        app.typeKey("q", modifierFlags: .command)
        let quit = app.wait(for: .notRunning, timeout: Self.timeout)
        XCTAssertTrue(quit, "Quitting asked something: a project was edited")
    }

    /// The fixture project with its playhead moved three frames on, and time to remember it.
    @MainActor
    private func openFixtureWithPlayheadMoved() -> XCUIElement {
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.isThere(within: Self.timeout), "Fixture project window")
        let playhead = Self.playhead(in: window)
        expect(playhead, toRead: "0:00.00", settled: true)
        for _ in 0..<3 { window.buttons["transport.stepForward"].click() }
        expect(playhead, toRead: Self.movedTime, settled: true)
        sleep(2)  // remembered half a second after the playhead rests
        return window
    }

    @MainActor
    @discardableResult
    private func openFixtureAndHideSpeed(restoresState: Bool = false, environment: [String: String] = [:])
        -> XCUIElement
    {
        // A launch that restores may bring up no window: the menu bar is there all the same.
        launch(restoresState: restoresState, environment: environment, expectsWindow: !restoresState)
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        XCTAssertTrue(sidebarObject("Speed").waitForExistence(timeout: Self.timeout))
        if restoresState {
            // A look at another app before the edit: AppKit keeps the windows it will restore when
            // the app stops being active, and here keeps the project as it is on disk (#825).
            XCUIApplication(bundleIdentifier: "com.apple.finder").activate()
            sleep(2)
            app.activate()
        }
        app.buttons["Hide Speed"].click()
        XCTAssertTrue(app.buttons["Show Speed"].waitForExistence(timeout: Self.timeout))
        return window
    }
}
