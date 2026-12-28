import XCTest

// ci-shard: 5
/// J94: while a start/finish line is placed, the sheet shows what the session's clip has of the place (#934): the dot,
/// the line or a gate, whichever was touched last. A session without a clip has the sheet as it was, and a clip that
/// nothing lines up with the session says so.
final class StartFinishPictureUITests: OnboardStudioUITestCase {
    private var outcome: XCUIElement { app.staticTexts["startFinish.outcome"] }
    private var line: XCUIElement { app.descendants(matching: .any)["startFinish.line"] }
    private var picture: XCUIElement { app.descendants(matching: .any)["startFinish.picture"] }
    private var words: XCUIElement { app.descendants(matching: .any)["startFinish.picture.words"] }

    @MainActor
    private func showTheSession() {
        launch(logbook: true, extraArguments: Self.atFirstLogbookSize)
        expectLogbookAtFirstSize()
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
    }

    @MainActor
    private func openTheSheet() {
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
    }

    @MainActor
    private func cancel() {
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")
    }

    @MainActor
    func testTheClipsPictureFollowsTheLine() throws {
        showTheSession()
        let clips = app.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4")

        // What there is to show is settled before the sheet has read the session, so nothing comes later.
        openTheSheet()
        XCTAssertFalse(picture.exists || words.exists, "A session without a clip has something of one in the sheet")
        cancel()

        // No clock and no line-up: there is nothing to say where in the clip the car is.
        testing("More Fixtures", "Add Fixture Clip to First Session")
        XCTAssertTrue(clips.firstMatch.waitForExistence(timeout: Self.timeout), "The session does not list its clip")
        openTheSheet()
        XCTAssertTrue(words.isThere(within: Self.timeout), "The sheet does not say why there is no picture")
        expect(words, toContain: "not lined up with the session yet", settled: true)
        XCTAssertFalse(picture.exists, "A clip that nothing lines up has a picture")
        cancel()

        testing("More Fixtures", "Add Fixture Clip Over the Best Lap")
        expect(clips.firstMatch, toContain: "Lined up by hand")
        openTheSheet()
        XCTAssertTrue(picture.isThere(within: Self.timeout), "No picture from the clip")
        expect(picture, toContain: "at the dot", settled: true)
        let done = app.buttons["startFinish.done"]
        XCTAssertTrue(
            done.isHittable && done.frame.maxY <= app.windows["Logbook"].frame.maxY,
            "Done is off the bottom of a 620-point Logbook: \(done.frame) in \(app.windows["Logbook"].frame)")

        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.isThere(within: Self.timeout), "No line was placed")
        expect(picture, toContain: "at the start/finish line")
        expect(words, toContain: "At the start/finish line. Lined up by hand.")

        // After a click on the map Space is still the map's, and the picture goes to the mark it chooses.
        choose("Gates I Place", inPopUpShowing: "Equal Distances")
        let gate = app.descendants(matching: .any)["startFinish.gate.1"].firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: Self.timeout), "No gates where the sectors begin")
        let middle = line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.click()
        expectKeyboardFocus(in: app.descendants(matching: .any)["startFinish.map"].firstMatch, "The map")
        app.typeKey(.space, modifierFlags: [])
        expect(picture, toContain: "at gate 1", settled: true)
        middle.click()
        expect(picture, toContain: "at the start/finish line", settled: true)
        cancel()
    }
}
