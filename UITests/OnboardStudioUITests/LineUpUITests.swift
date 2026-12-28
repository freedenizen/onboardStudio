import XCTest

// ci-shard: 1
/// J4: see how a clip is lined up with its session in the Logbook, and correct it beside the picture,
/// the traces and the map (#929). A video made from the session follows it (#930).
final class LineUpUITests: OnboardStudioUITestCase {
    @MainActor
    func testAClipIsLinedUpInTheLogbook() throws {
        let logbook = try openTheClipsLineUp()
        let place = logbook.buttons["lineUp.placeAtStart"]

        // The laps are drawn before anything is pressed: until they are, the controls move.
        for panel in ["analysis.delta", "analysis.map"] {
            XCTAssertTrue(
                logbook.descendants(matching: .any).matching(identifier: panel).firstMatch
                    .waitForExistence(timeout: Self.timeout * 2), "No \(panel)")
        }

        // Placed at the start, the first lap's picture is there with the traces and the map. It comes
        // in over the controls, so the steps wait for it.
        reveal(place)
        place.click()
        let start = logbook.staticTexts["lineUp.start"]
        expect(start, toRead: "Starts 0:00.000 into the session")
        let play = logbook.buttons["analysis.picture.play"]
        XCTAssertTrue(play.waitForExistence(timeout: Self.timeout), "No picture")
        expectEnabled(play, "The picture is not at the cursor")

        // The clip ends long before the lap: playing ends with it. The cursor having moved is what
        // says it played; its second or two as Pause can be over before a runner looks.
        let cursor = logbook.staticTexts["analysis.cursor"]
        let before = words(of: cursor)
        play.click()
        let moved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@ AND label != %@", before, before), object: cursor)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: Self.timeout), .completed, "Play moved no cursor")
        let ended = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "title == 'Play' OR label == 'Play'"), object: play)
        XCTAssertEqual(
            XCTWaiter().wait(for: [ended], timeout: Self.timeout), .completed, "It went on after the clip's end")

        // A second, then one frame of the clip's own 30 a second; each is one step of Undo.
        let second = logbook.buttons["lineUp.later.second"]
        reveal(second)
        second.click()
        expect(start, toRead: "Starts 0:01.000 into the session", settled: true)
        let frame = logbook.buttons["lineUp.later.frame"]
        expectEnabled(frame, "No step of a frame")
        reveal(frame)
        frame.click()
        expect(start, toRead: "Starts 0:01.033 into the session", settled: true)
        XCTAssertTrue(undoRedoTitles().undo.contains("Nudge Clip"), "Undo names no nudge: \(undoRedoTitles().undo)")
        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "Starts 0:01.000 into the session")

        // The same steps are in the menu bar.
        menu("Session", "Clip Line-Up", "Move Clip a Tenth of a Second Later")
        expect(start, toRead: "Starts 0:01.100 into the session", settled: true)
        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "Starts 0:01.000 into the session", settled: true)

        // Cleared, nothing places it; Undo brings the line-up back.
        let clear = logbook.buttons["lineUp.clear"]
        reveal(clear)
        clear.click()
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout), "Clear Line-Up left the clip placed")
        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "Starts 0:01.000 into the session", settled: true)

        app.typeKey("1", modifierFlags: .command)
        let clip = logbook.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        XCTAssertTrue(clip.isThere(within: Self.timeout), "The session does not list its clip")
        expect(clip, toContain: "Lined up by hand")
    }

    /// A new video follows the Logbook's line-up (#930): a clip moved there moves here, and the video can stop
    /// following and be asked to follow again.
    @MainActor
    func testANewVideoFollowsTheLogbooksLineUp() throws {
        let logbook = try openTheClipsLineUp()
        let video = makeAVideo(from: logbook)
        let follows = app.descendants(matching: .any).matching(identifier: "sync.followsLogbook").firstMatch

        // The inspector says who lines the clip up, and its button goes there.
        XCTAssertTrue(follows.isThere(within: Self.timeout), "The clip does not follow the Logbook")
        expect(follows, toContain: "lined up by hand", settled: true)
        let lineUp = app.buttons["sync.lineUpInLogbook"]
        reveal(lineUp)
        lineUp.click()
        let later = logbook.buttons["lineUp.later.second"]
        XCTAssertTrue(later.waitForExistence(timeout: Self.timeout * 2), "The Logbook did not show the controls")
        reveal(later)
        later.click()
        expect(logbook.staticTexts["lineUp.start"], toRead: "Starts 0:01.000 into the session")

        // The video has moved with it, and says so.
        menu("Window", video)
        expectStatus(containing: "starts 1 s later in its session", settled: true)

        // On its own again: the Logbook's line-up is offered, not taken.
        let stop = app.buttons["sync.stopFollowing"]
        reveal(stop)
        stop.click()
        let follow = app.buttons["sync.followLogbook"]
        XCTAssertTrue(follow.waitForExistence(timeout: Self.timeout), "Following again is not offered")
        XCTAssertFalse(follows.exists, "The clip still follows the Logbook")
        // The two agree, so there is nothing to ask.
        reveal(follow)
        follow.click()
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout), "The clip does not follow again")
        menu("Edit", "Undo Follow the Logbook's Line-Up")
        XCTAssertTrue(follow.waitForExistence(timeout: Self.timeout), "Undo did not stop following")
    }

    /// A video whose line-up is not the Logbook's is asked which is right (#930), as one from an earlier version
    /// is: Cancel changes nothing, and Return keeps the video's own, which the Logbook then has.
    @MainActor
    func testFollowingAgainAsksWhichLineUpIsRight() throws {
        let logbook = try openTheClipsLineUp()
        makeAVideo(from: logbook)
        let stop = app.buttons["sync.stopFollowing"]
        XCTAssertTrue(stop.waitForExistence(timeout: Self.timeout), "The clip does not follow the Logbook")
        reveal(stop)
        stop.click()
        let follow = app.buttons["sync.followLogbook"]
        XCTAssertTrue(follow.waitForExistence(timeout: Self.timeout), "Following again is not offered")

        // The video's own line-up, a second from the Logbook's.
        app.buttons["toolbar.sync"].click()
        let done = app.buttons["sync.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "Sync did not open the panel")
        app.buttons["sync.video+1s"].click()
        done.click()
        let offset = app.textFields["sync.offset"]
        expect(offset, toRead: "1", settled: true)

        let sheet = projectWindows.firstMatch.sheets
        let keep = sheet.buttons["Keep This Video's Line-Up"]
        reveal(follow)
        follow.click()
        XCTAssertTrue(keep.waitForExistence(timeout: Self.timeout), "Nothing was asked")
        XCTAssertTrue(sheet.buttons["Use the Logbook's"].exists, "The Logbook's line-up is not offered")
        sheet.buttons["Cancel"].click()
        XCTAssertTrue(keep.waitForNonExistence(timeout: Self.timeout), "Cancel left the question up")
        XCTAssertTrue(follow.exists, "Cancel let the clip follow")
        expect(offset, toRead: "1", settled: true)

        follow.click()
        XCTAssertTrue(keep.waitForExistence(timeout: Self.timeout), "Nothing was asked the second time")
        app.typeKey(.return, modifierFlags: [])
        expectStatus(containing: "The Logbook has this video's line-up now", settled: true)
        expect(offset, toRead: "1", settled: true)
        let lineUp = app.buttons["sync.lineUpInLogbook"]
        XCTAssertTrue(lineUp.waitForExistence(timeout: Self.timeout), "The clip does not follow")
        reveal(lineUp)
        lineUp.click()
        expect(logbook.staticTexts["lineUp.start"], toRead: "Starts 0:01.000 into the session")
    }

    /// The clip placed at the session's start, and a new video of the session with the clip selected. Answers
    /// the video's title.
    @MainActor
    @discardableResult
    private func makeAVideo(from logbook: XCUIElement) -> String {
        let place = logbook.buttons["lineUp.placeAtStart"]
        reveal(place)
        place.click()
        expect(logbook.staticTexts["lineUp.start"], toRead: "Starts 0:00.000 into the session", settled: true)
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(sessionNewProject.isReady(within: Self.timeout), "No New Video on the session")
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.isThere(within: Self.timeout), "No new video")
        let clip = sidebarInput("test-3s")
        XCTAssertTrue(clip.isReady(within: Self.timeout * 2), "The clip is not in the video")
        clip.click()
        return projectWindows.firstMatch.title
    }

    /// A session at a circuit given a clip that nothing lines up with it, as far as the controls: first
    /// from the menu bar, while it has no clip, then from the clip itself. The Logbook's window.
    @MainActor
    private func openTheClipsLineUp() throws -> XCUIElement {
        launch(logbook: true)
        let logbook = app.windows["Logbook"]
        XCTAssertTrue(logbook.isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()

        // A session with no clip says how it gets one.
        menu("Session", "Line Up Clip with Data…")
        XCTAssertTrue(
            logbook.staticTexts["lineUp.noClip"].isThere(within: Self.timeout * 2), "No word of a clip")
        testing("More Fixtures", "Add Fixture Clip to First Session")
        let place = logbook.buttons["lineUp.placeAtStart"]
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout), "Nothing to place the clip with")
        logbook.buttons["lineUp.done"].click()
        XCTAssertTrue(place.waitForNonExistence(timeout: Self.timeout), "Done left the controls")

        // The clip says it is not lined up, and its button goes back to the controls.
        app.typeKey("1", modifierFlags: .command)
        let clip = logbook.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        XCTAssertTrue(clip.isThere(within: Self.timeout), "The session does not list its clip")
        expect(clip, toContain: "Not lined up", settled: true)
        let lineUp = logbook.buttons["logbook.clip.test-3s.mp4.lineUp"]
        reveal(lineUp)
        lineUp.click()
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout * 2), "Line Up… did not show the controls")
        return logbook
    }

    @MainActor
    private func expectEnabled(_ element: XCUIElement, _ message: String) {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: Self.timeout), .completed, message)
    }

    @MainActor
    private func words(of text: XCUIElement) -> String {
        if let value = text.value as? String, !value.isEmpty { return value }
        return text.label
    }
}
