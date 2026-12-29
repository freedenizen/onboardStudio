import XCTest

// ci-shard: 3
/// J1: the app explains itself on first launch.
final class FirstLaunchUITests: OnboardStudioUITestCase {
    @MainActor
    func testWelcomeAndGettingStarted() throws {
        launch()
        XCTAssertTrue(app.staticTexts["welcome.title"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.buttons["welcome.addVideo"].exists)
        XCTAssertTrue(app.buttons["Open the Sample Video"].exists)
        XCTAssertTrue(app.staticTexts["Getting Started"].exists)
        for step in ["Add a clip", "Add the data", "Add gauges", "Export"] {
            XCTAssertTrue(app.staticTexts[step].exists, "Getting Started lists “\(step)”")
        }
        // Nothing to lay out, sync or export yet.
        XCTAssertFalse(app.buttons["toolbar.sync"].isEnabled)
        XCTAssertFalse(app.buttons["toolbar.export"].isEnabled)
        XCTAssertTrue(app.buttons["toolbar.addVideo"].isEnabled)
    }

    @MainActor
    func testTourStepsThroughAndCanBeRepeated() throws {
        launch(tourSeen: false)
        let step = app.staticTexts["tour.step"]
        XCTAssertTrue(step.isThere(within: Self.timeout), "The first-run tour did not appear")
        expect(step, toRead: "1 of 3", settled: true)
        app.buttons["tour.next"].click()
        expect(step, toRead: "2 of 3", settled: true)
        app.buttons["tour.next"].click()
        expect(step, toRead: "3 of 3", settled: true)
        XCTAssertEqual(app.buttons["tour.next"].label, "Done")
        // Done alone: Skip would do the same on the last card (#793).
        XCTAssertFalse(app.buttons["tour.skip"].exists, "Skip beside Done on the last card")
        app.buttons["tour.next"].click()
        XCTAssertTrue(step.waitForNonExistence(timeout: Self.timeout))
        // Help ▸ Take the Tour brings it back; Skip dismisses it at once.
        menu("Help", "Take the Tour")
        XCTAssertTrue(step.isThere(within: Self.timeout))
        expect(step, toRead: "1 of 3", settled: true)
        app.buttons["tour.skip"].click()
        XCTAssertTrue(step.waitForNonExistence(timeout: Self.timeout))
    }

    @MainActor
    func testShortcutsWindowOpens() throws {
        launch()
        // The guide leads the Help menu under the name every Mac app's has, and the two documents
        // for someone writing a script are in a menu of their own (#700). It is not chosen here:
        // that would open Help Viewer on the runner.
        let help = app.menuBars.menuBarItems["Help"]
        XCTAssertTrue(help.isReady(within: Self.timeout), "No Help menu")
        help.click()
        XCTAssertTrue(
            help.menus.menuItems["Onboard Studio Help"].waitForExistence(timeout: Self.timeout),
            "Help ▸ Onboard Studio Help is missing")
        XCTAssertTrue(help.menus.menuItems["Developer Reference"].exists, "Help ▸ Developer Reference is missing")
        app.typeKey(.escape, modifierFlags: [])
        menu("Help", "Keyboard Shortcuts")
        let shortcuts = app.windows["Keyboard Shortcuts"]
        XCTAssertTrue(shortcuts.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["Add clip"].exists)
        // The Logbook's four views, as its picker has them; the line named three (#866).
        XCTAssertTrue(shortcuts.staticTexts["⌘1 / ⌘2 / ⌘3 / ⌘4"].exists, "The Logbook's views are not ⌘1 to ⌘4")
        XCTAssertTrue(shortcuts.staticTexts["In the Logbook: sessions, trends, season, analysis"].exists)
        // A window that can be made larger: the zoom button is dimmed on one that cannot (#866).
        XCTAssertTrue(
            shortcuts.buttons[XCUIIdentifierZoomWindow].isEnabled, "The Keyboard Shortcuts window cannot be resized")
    }

    /// Files can be dropped anywhere in the window; a folder is not one. It used to be added as a
    /// data file that could only fail, with the error's debug description for a message (#466).
    @MainActor
    func testADroppedFolderIsNotAddedAndSaysWhy() throws {
        launch()
        testing("Drop Fixture Folder")
        expectStatus(containing: "is a folder, and a video takes files", settled: true)
        let inputs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'input.'"))
        XCTAssertEqual(inputs.count, 0, "The folder was added as an input")
    }
}

// ci-shard: 1
/// J8: timeline zoom, snapping and the transport.
/// #54: markers on the timeline, and walking between them.
final class MarkerUITests: OnboardStudioUITestCase {
    @MainActor
    func testMarkersAreAddedListedAndJumpedBetween() throws {
        launch()
        addFixtureVideo()

        // M at the playhead, then move on and add a second one.
        menu("Marker", "Add Marker")
        XCTAssertTrue(
            app.staticTexts["markerRow.Marker 1"].isThere(within: Self.timeout), "No marker in the list")
        menu("Playback", "Step Forward")
        menu("Playback", "Step Forward")
        menu("Marker", "Add Marker")
        XCTAssertTrue(app.staticTexts["markerRow.Marker 2"].isThere(within: Self.timeout))

        // Walking back and forth reports the marker it lands on in the status line.
        menu("Marker", "Previous Marker")
        expectStatus(containing: "Marker 1")
        menu("Marker", "Next Marker")
        expectStatus(containing: "Marker 2")
        // Past the last one there is nowhere to go, and it says so rather than jumping to 0.
        menu("Marker", "Next Marker")
        expectStatus(containing: "No marker that way")

        // Deleting leaves the other, and undo brings it back.
        menu("Marker", "Delete Marker")
        XCTAssertTrue(app.staticTexts["markerRow.Marker 2"].waitForNonExistence(timeout: Self.timeout))
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            app.staticTexts["markerRow.Marker 2"].isThere(within: Self.timeout), "Undo did not restore it")

        // Named as it is added. The dialog's field says what it is, as nothing beside it does (#1030).
        menu("Marker", "Add and Name Marker…")
        let dialog = app.dialogs.firstMatch
        let field = dialog.textFields.firstMatch
        expect(field, isNamedOnce: "Marker Name")
        dialog.buttons["Cancel"].click()
        XCTAssertTrue(field.waitForNonExistence(timeout: Self.timeout), "The dialog stayed")
    }
}

// ci-shard: 1
/// #54: trimming a video to the playhead, with Resolve's ⇧[ / ⇧].
final class TrimUITests: OnboardStudioUITestCase {
    @MainActor
    func testTrimsAVideoToThePlayheadAndRefusesWhenItCannot() throws {
        launch()
        addFixtureVideo()
        sidebarInput("test-3s").click()

        // At the very start there is nothing before the playhead to drop, and saying so beats
        // silently doing nothing or trimming the clip away.
        menu("Video", "Trim Start to Playhead")
        expectStatus(containing: "Put the playhead inside", settled: true)

        // Step a few frames in, then trim; the start position follows the playhead.
        for _ in 0..<10 { app.typeKey(".", modifierFlags: []) }
        menu("Video", "Trim Start to Playhead")
        expectStatus(containing: "Trimmed the start")

        let start = app.textFields["sync.startPosition"]
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout))
        XCTAssertNotEqual(start.value as? String, "0", "The start position did not move")

        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "0")
    }
}

// ci-shard: 5
/// #51: the data file shows where its laps are, and the playhead can jump between them.
final class LapUITests: OnboardStudioUITestCase {
    @MainActor
    func testJumpsBetweenTheLapsOfTheDataFile() throws {
        launch()
        addFixtureVideo()
        addFixtureData()

        // The fixture's laps start at 0, 4 and 8 s of the data. Jumping reports the lap it lands
        // on, with its time.
        menu("Marker", "Next Lap")
        expectStatus(containing: "Lap 1")

        menu("Marker", "Previous Lap")
        expectStatus(containing: "Lap 0")

        // Before the first lap there is nowhere to go, and it says so rather than sitting silent.
        menu("Marker", "Previous Lap")
        expectStatus(containing: "No lap that way")
    }

    /// A data file that runs on after the video ends is cut off where the timeline ends. Its bar
    /// used to be drawn to its own length and centred in the lane, so its laps and the playhead
    /// mark sat minutes away from the ruler, and the bar reached out of the window (#463).
    @MainActor
    func testADataFileLongerThanTheVideoStaysOnTheRuler() throws {
        launch()
        addFixtureVideo()  // three seconds
        testing("Add Fixture Data (Coaching Laps)")  // a little under three minutes
        XCTAssertTrue(sidebarInput("coaching-laps").isThere(within: Self.timeout), "Data not listed")
        let bar = app.descendants(matching: .any).matching(identifier: "timeline.data.coaching-laps").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: Self.timeout), "No bar for the data file on the timeline")
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(bar.frame), "The data bar reaches out of the window: \(bar.frame) in \(window)")
        XCTAssertEqual(bar.value as? String, "4 laps")
    }

    /// Has the clip of three seconds show the pair from the session's thirtieth. The Logbook lines the second file up
    /// (#936), 17.5 s into the first: with both at the clip's start, it would have nothing in the video, and no bar.
    @MainActor
    private func showTheThirtiethSecond() {
        sidebarInput("line-up-logger").click()
        let start = app.textFields["sync.startPosition"]
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout), "The first file cannot be placed")
        reveal(start)
        start.click()
        expectKeyboardFocus(in: start, "The start position")
        app.typeKey("a", modifierFlags: .command)
        app.typeText("30\r")
    }

    /// Two data files have a lane each, one under the other, each bar with its own name. They
    /// shared one lane, their names and lap marks drawn over each other (#868). A click on a bar
    /// selects that file alone.
    @MainActor
    func testTwoDataFilesHaveALaneEach() throws {
        launch()
        addFixtureVideo()
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        answerWhoseFile("line-up-ecu.csv", with: "This Session")
        XCTAssertTrue(sidebarInput("line-up-ecu").isThere(within: Self.timeout), "Second file not listed")
        showTheThirtiethSecond()

        let bars = app.descendants(matching: .any)
        let first = bars.matching(identifier: "timeline.data.line-up-logger").firstMatch
        let second = bars.matching(identifier: "timeline.data.line-up-ecu").firstMatch
        XCTAssertTrue(first.isThere(within: Self.timeout), "No bar for the first file")
        XCTAssertTrue(second.waitForExistence(timeout: Self.timeout), "No bar for the second file")
        XCTAssertEqual(first.label, "line-up-logger")
        XCTAssertEqual(second.label, "line-up-ecu")
        XCTAssertLessThanOrEqual(
            first.frame.maxY, second.frame.minY,
            "The second file's bar is not in a lane under the first's: \(first.frame), \(second.frame)")
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(second.frame), "The second lane is out of the window: \(second.frame)")

        // Each bar selects its own file, which the inspector then shows.
        let label = app.textFields["input.label"]
        repeatUntil(label, matches: NSPredicate(format: "value == 'line-up-ecu'"), "The second bar's file") {
            second.click()
        }
        repeatUntil(label, matches: NSPredicate(format: "value == 'line-up-logger'"), "The first bar's file") {
            first.click()
        }
    }

    /// A second data file added and read with the editor at its least size, and a status message
    /// over it: on CI's screen the window left the screen once the file had been read and the app
    /// stopped (#877). The window stays where it is, with a lane for each file.
    @MainActor
    func testASecondDataFileIsReadInTheSmallestWindow() throws {
        launch()
        addFixtureVideo()
        let window = projectWindows.firstMatch
        holdAtItsSmallest(window)
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").waitForExistence(timeout: Self.timeout), "First file not listed")
        expectStillOnScreen(window, after: "The first file read")
        expectToFitTheSmallestScreen(window.frame.height, "The first file read")
        answerWhoseFile("line-up-ecu.csv", with: "This Session")
        XCTAssertTrue(sidebarInput("line-up-ecu").waitForExistence(timeout: Self.timeout), "Second file not listed")
        expectStillOnScreen(window, after: "The second file read")
        expectToFitTheSmallestScreen(window.frame.height, "The second file read")
        showTheThirtiethSecond()

        let second = app.descendants(matching: .any).matching(identifier: "timeline.data.line-up-ecu").firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: Self.timeout), "No bar for the second file")
        XCTAssertTrue(
            window.frame.contains(second.frame), "The second lane \(second.frame) is out of the window \(window.frame)")
    }
}

// ci-shard: 2
/// #54: splitting a video at the playhead.
final class SplitUITests: OnboardStudioUITestCase {
    @MainActor
    func testSplitsAVideoIntoTwoHalvesThatSwapAtTheCut() throws {
        launch()
        addFixtureVideo()
        sidebarInput("test-3s").click()

        // On the very edge there is no second half to make, and it says so.
        menu("Video", "Split at Playhead")
        expectStatus(containing: "Put the playhead inside", settled: true)

        for _ in 0..<20 { app.typeKey(".", modifierFlags: []) }
        menu("Video", "Split at Playhead")
        expectStatus(containing: "Split test-3s")

        // A second input, a second video object to show it, and a segment to swap them over —
        // without all three the second half would never appear on screen.
        XCTAssertTrue(sidebarInput("test-3s 2").isThere(within: Self.timeout), "No second input")
        XCTAssertTrue(sidebarObject("Camera 2").waitForExistence(timeout: Self.timeout), "No second camera object")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            sidebarInput("test-3s 2").waitForNonExistence(timeout: Self.timeout), "Undo left the split behind")
    }
}

// ci-shard: 1
/// #54: the data half — trimming and splitting a data file, not just a video.
final class DataEditingUITests: OnboardStudioUITestCase {
    @MainActor
    func testTrimsAndSplitsTheDataFile() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        sidebarInput("racerender-basic").click()

        // Trim the start to the playhead; the data's own trim field picks it up.
        for _ in 0..<15 { app.typeKey(".", modifierFlags: []) }
        menu("Video", "Trim Start to Playhead")
        expectStatus(containing: "Trimmed the start of racerender-basic")

        let trimStart = app.textFields["data.trimStart"]
        XCTAssertTrue(trimStart.waitForExistence(timeout: Self.timeout), "No data trim field")
        reveal(trimStart)
        XCTAssertNotEqual(trimStart.value as? String, "", "The data trim did not move")

        app.typeKey("z", modifierFlags: .command)

        // Splitting a data file works the same way a video does, gauges and all.
        for _ in 0..<5 { app.typeKey(".", modifierFlags: []) }
        menu("Video", "Split at Playhead")
        expectStatus(containing: "Split racerender-basic")
        XCTAssertTrue(
            sidebarInput("racerender-basic 2").waitForExistence(timeout: Self.timeout), "No second data input")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(sidebarInput("racerender-basic 2").waitForNonExistence(timeout: Self.timeout))
    }
}

// ci-shard: 3
final class TimelineUITests: OnboardStudioUITestCase {
    @MainActor
    func testZoomSnapAndTransport() throws {
        launch()
        addFixtureVideo()
        // The lane shows the video and the ruler spans its 3 s.
        XCTAssertTrue(app.staticTexts["test-3s"].waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["0:03"].exists)
        let fit = app.buttons["transport.fit"]
        XCTAssertFalse(fit.isEnabled, "Zoom to fit is a no-op at 1×")
        app.buttons["transport.zoomIn"].click()
        XCTAssertTrue(fit.isEnabled)
        app.typeKey("=", modifierFlags: .command)
        fit.click()
        XCTAssertFalse(fit.isEnabled, "Zoom to fit returns to 1×")
        app.buttons["transport.snap"].click()
        app.buttons["transport.snap"].click()
        // Transport: one frame forward is 1/30 s; Go to start returns to zero.
        expect(transportTime, toRead: "0:00.00", settled: true)
        app.buttons["transport.stepForward"].click()
        expect(transportTime, toRead: "0:00.03", settled: true)
        app.buttons["transport.stepForward"].click()
        expect(transportTime, toRead: "0:00.07", settled: true)
        app.buttons["transport.stepBack"].click()
        expect(transportTime, toRead: "0:00.03", settled: true)
        app.buttons["transport.start"].click()
        expect(transportTime, toRead: "0:00.00")
    }

    /// #106: a click on a clip in the timeline puts the playhead where it landed, as well as
    /// selecting the clip, the way every editor does.
    @MainActor
    func testClickingAClipMovesThePlayhead() throws {
        launch()
        addFixtureVideo()
        let label = app.staticTexts["test-3s"]
        XCTAssertTrue(label.isThere(within: Self.timeout))
        expect(transportTime, toRead: "0:00.00", settled: true)
        // Well to the right of the clip's name, still on the clip.
        label.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 250, dy: 0)).click()
        let moved = NSPredicate(format: "value != '0:00.00' AND value BEGINSWITH '0:0'")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: moved, object: transportTime)], timeout: 10),
            .completed, "The playhead stayed at \(transportTime.value ?? "nil")")
    }

    /// #230: J-K-L shuttle, and I/O marking a range the export sheet offers.
    @MainActor
    func testShuttleAndInOutRange() throws {
        launch()
        addFixtureVideo()
        let play = app.buttons["transport.play"]
        XCTAssertTrue(play.waitForExistence(timeout: Self.timeout))
        // L plays, L again doubles, K stops — back to back, as the fixture is 3 s long.
        app.typeKey("l", modifierFlags: [])
        app.typeKey("l", modifierFlags: [])
        app.typeKey("k", modifierFlags: [])
        expectStatus(containing: "forward at 2×")
        expect(play, toRead: "Play")
        // Played to the end, the button says Play again rather than staying on Pause. Not waiting
        // to see Pause first: on a slow runner the 3 s clip can finish before the check runs.
        menu("Playback", "Go to Start")
        expect(transportTime, toRead: "0:00.00")
        // Once on CI this L was dropped and the playhead never left the start (#308). Another L
        // only doubles the speed, so it is pressed again until the playhead moves.
        repeatUntil(transportTime, matches: NSPredicate(format: "value != %@", "0:00.00"), "Play with L") {
            app.typeKey("l", modifierFlags: [])
        }
        expect(transportTime, toRead: "0:03.00")
        expect(play, toRead: "Play", settled: true)

        // I at 0.5 s, O at 1.5 s: the ruler shows the range and export offers it.
        menu("Playback", "Go to Start")
        for _ in 0..<15 { app.typeKey(".", modifierFlags: []) }
        app.typeKey("i", modifierFlags: [])
        expectStatus(containing: "In at 0:00.50", settled: true)
        for _ in 0..<30 { app.typeKey(".", modifierFlags: []) }
        app.typeKey("o", modifierFlags: [])
        expectStatus(containing: "Out at 0:01.50")
        XCTAssertTrue(app.descendants(matching: .any)["ruler.inOut"].waitForExistence(timeout: Self.timeout))
        app.buttons["toolbar.export"].click()
        let range = app.popUpButtons.matching(NSPredicate(format: "value BEGINSWITH 'In to out'")).firstMatch
        XCTAssertTrue(range.waitForExistence(timeout: Self.timeout), "Export does not offer the marked range")
        XCTAssertEqual(range.value as? String, "In to out (0:00.50 – 0:01.50)")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(range.waitForNonExistence(timeout: Self.timeout))

        // ⌥X clears it.
        app.typeKey("x", modifierFlags: .option)
        XCTAssertTrue(app.descendants(matching: .any)["ruler.inOut"].waitForNonExistence(timeout: Self.timeout))
    }
}
