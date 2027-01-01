import XCTest

// ci-shard: 4
/// J93: a video's data is mapped where its session is, in the Logbook, and a video from before that is asked
/// (#933). The columns typed here are in no file: what is tested is whose mapping is in force.
final class VideoMappingUITests: OnboardStudioUITestCase {
    private var throttle: XCUIElement { app.staticTexts["attribute.throttle"] }
    private var throttleSource: XCUIElement { app.textFields["attribute.throttle.source"] }
    private var explanation: XCUIElement { app.staticTexts["attributes.explanation"] }
    private var offer: XCUIElement { app.buttons["attributes.followLogbook"] }
    private var follows: XCUIElement { app.staticTexts["attributes.followsLogbook"] }

    /// Adds the fixture, which becomes a session with no car, and maps its throttle there from the video.
    @MainActor
    private func mapTheThrottleFromTheVideo() {
        launch()
        addFixtureData()
        selectFollowingData()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: "This session only")
        setSource(of: "throttle", to: "wired_9")
        expect(throttle, toContain: "wired_9", settled: true)
    }

    /// The Edit menu's `item`, by looking: it is closed again.
    @MainActor
    private func expectEditMenu(toHave item: String) {
        let bar = app.menuBars.menuBarItems["Edit"]
        bar.click()
        XCTAssertTrue(bar.menus.menuItems[item].waitForExistence(timeout: Self.timeout), "No Edit ▸ \(item)")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// The question, which is a sheet of the window it is asked in, answered.
    @MainActor
    private func answer(_ button: String) {
        let choice = app.sheets.buttons[button].firstMatch
        XCTAssertTrue(choice.isReady(within: Self.timeout), "No “\(button)” in the question")
        choice.click()
        XCTAssertTrue(choice.waitForNonExistence(timeout: Self.timeout), "The question is still there")
    }

    /// Mapped from the video, it is the session's, and the video has no level of its own. Undo in the window
    /// takes it back, and is not the video's Undo.
    @MainActor
    func testAVideoIsMappedOnItsSession() throws {
        mapTheThrottleFromTheVideo()
        for level in ["project", "input.racerender-basic"] {
            XCTAssertFalse(
                app.descendants(matching: .any).matching(identifier: "attributes.scope.\(level)").firstMatch.exists,
                "A video that follows the Logbook has a level of its own")
        }
        expect(statusLine, toContain: "Throttle", settled: true)
        expectEditMenu(toHave: "Undo Change Attribute Mapping")
        // The editor to the front: its last step is the file.
        app.typeKey("`", modifierFlags: .command)
        expectEditMenu(toHave: "Undo Add Data")
        menu("Window", "Attributes")
        menu("Edit", "Undo Change Attribute Mapping")
        expect(throttleSource, toRead: "")
    }

    /// #993: a data file relinked to another day's drive, which the Logbook does not have, goes with no session any
    /// more, and the inspector says so. Undo gives it its session back.
    @MainActor
    func testADataFileRelinkedToAnotherDriveLeavesItsSession() throws {
        launch()
        addFixtureData()
        selectFollowingData()
        let leftIt = app.staticTexts["input.noSession"]
        XCTAssertFalse(leftIt.exists, "It has left its session unasked")
        testing("More Fixtures", "Relink Data to Another Drive")
        XCTAssertTrue(
            leftIt.waitForExistence(timeout: Self.timeout * 2), "The inspector does not say it has no session")
        expect(leftIt, toContain: "Add Files to Logbook…")
        expect(statusLine, toContain: "It goes with no session in the Logbook")
        menu("Edit", "Undo Relink Input")
        XCTAssertTrue(leftIt.waitForNonExistence(timeout: Self.timeout), "Undo did not give the session back")
        XCTAssertTrue(follows.isThere(within: Self.timeout), "It does not follow its session again")
    }

    /// The video as an earlier version saved it, its session's throttle on `wired_9`, and its data file selected.
    @MainActor
    private func openTheEarlierVideo() {
        mapTheThrottleFromTheVideo()
        app.windows["attributes"].buttons[XCUIIdentifierCloseWindow].click()
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("racerender-basic").isReady(within: Self.timeout), "Data not listed")
        sidebarInput("racerender-basic").click()
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "No offer to follow the Logbook")
        XCTAssertFalse(follows.exists, "It follows unasked")
    }

    /// Opens the window on the data file selected in the video, which is in front, or on its session, and reads
    /// the column the throttle is from there; back to the video.
    @MainActor
    private func expectTheThrottle(from column: String, at level: String) {
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: level)
        expect(throttleSource, toRead: column, settled: true)
        app.typeKey("`", modifierFlags: .command)
    }

    /// A video an earlier version saved keeps its mapping until asked, and Undo gives it back.
    @MainActor
    func testAnEarlierVideoFollowsWhenItsDriverSaysSo() throws {
        openTheEarlierVideo()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: "This file only", settled: true)
        XCTAssertFalse(text(of: throttle).contains("wired_9"), "The session's mapping reached it")
        let follow = app.buttons["attributes.window.followLogbook"]
        XCTAssertTrue(follow.isReady(within: Self.timeout), "No offer above the rows")
        follow.click()
        answer("Cancel")
        expect(explanation, toContain: "This file only", settled: true)
        follow.click()
        answer("Use the Logbook's")
        expect(explanation, toContain: "This session only")
        expect(throttle, toContain: "wired_9", settled: true)

        app.typeKey("`", modifierFlags: .command)
        XCTAssertTrue(follows.isThere(within: Self.timeout), "The inspector does not say it follows")
        menu("Edit", "Undo Follow the Logbook's Mapping")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "Undo did not give the video its own back")
        expectTheThrottle(from: "", at: "This file only")
    }

    /// Keep gives the session the video's mapping, over its own. The video's Undo and Redo are about whether the
    /// video follows; the session's is taken back in the Attributes window.
    @MainActor
    func testKeepingTheVideosMappingGivesItToTheSession() throws {
        openTheEarlierVideo()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: "This file only")
        setSource(of: "throttle", to: "own_3")
        expect(throttle, toContain: "own_3", settled: true)
        app.buttons["attributes.window.followLogbook"].click()
        // Return answers nothing: the session has a setting of its own, which Keep replaces.
        let keep = app.sheets.buttons["Keep This Video's Mapping"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: Self.timeout), "The video's mapping cannot be kept")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertFalse(keep.waitForNonExistence(timeout: 2), "Return answered the question")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(keep.waitForNonExistence(timeout: Self.timeout), "Escape did not cancel")
        expect(explanation, toContain: "This file only", settled: true)
        app.buttons["attributes.window.followLogbook"].click()
        answer("Keep This Video's Mapping")
        expect(explanation, toContain: "This session only")
        expect(throttleSource, toRead: "own_3")
        expect(statusLine, toContain: "before you quit", settled: true)

        app.typeKey("`", modifierFlags: .command)
        menu("Edit", "Undo Follow the Logbook's Mapping")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "Undo did not stop it following")
        expectTheThrottle(from: "own_3", at: "This file only")
        menu("Edit", "Redo Follow the Logbook's Mapping")
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout), "Redo did not have it follow again")
        expectTheThrottle(from: "own_3", at: "This session only")

        menu("Window", "Attributes")
        menu("Edit", "Undo Change Attribute Mapping")
        expect(throttleSource, toRead: "wired_9")
    }

    /// A second file in an older video follows its session, and the old one goes on by itself. Once something is
    /// set for the video, a file added reads that, and is offered the Logbook's.
    @MainActor
    func testAFileAddedToAnEarlierVideoReadsWhatIsSetForTheVideo() throws {
        openTheEarlierVideo()
        let (second, file) = ("racechrono-v3-noisy", "racechrono-v3-noisy.csv")
        testing("Add Fixture Data (Noisy CAN)")
        answerWhoseFile(file, with: "New Session")
        XCTAssertTrue(sidebarInput(second).isReady(within: Self.timeout), "The second file was not added")
        selectFollowingData(second)
        sidebarInput("racerender-basic").click()
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "The old file follows with the new one")
        menu("Edit", "Undo Add Data")
        XCTAssertTrue(sidebarInput(second).waitForNonExistence(timeout: Self.timeout), "Undo left the file")

        sidebarInput("racerender-basic").click()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        chooseScope("This Video")
        // The field is there on the level before, under the same name.
        expect(explanation, toContain: "that do not follow the Logbook")
        setSource(of: "throttle", to: "video_5")
        expect(throttle, toContain: "video_5", settled: true)
        app.typeKey("`", modifierFlags: .command)
        // The Logbook has it as a session by now, so nothing is asked.
        testing("Add Fixture Data (Noisy CAN)")
        XCTAssertTrue(sidebarInput(second).isThere(within: Self.timeout), "The file was not added again")
        expectStatus(containing: "reads the mapping set in this video", settled: true)
        sidebarInput(second).click()
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "Following is not offered")
        XCTAssertFalse(follows.exists, "What is set for the video was dropped")
        app.typeKey("a", modifierFlags: [.command, .option])
        expect(explanation, toContain: "This file only")
        expect(throttle, toContain: "video_5", settled: true)
    }
}
