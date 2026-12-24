import XCTest

// ci-shard: 1
/// J4: see how a clip is lined up with its session in the Logbook, and correct it beside the picture,
/// the traces and the map (#929).
final class LineUpUITests: OnboardStudioUITestCase {
    @MainActor
    func testAClipIsLinedUpInTheLogbook() throws {
        launch(logbook: true)
        let logbook = app.windows["Logbook"]
        XCTAssertTrue(logbook.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()

        // A session with no clip says how it gets one.
        menu("Session", "Line Up Clip with Data…")
        XCTAssertTrue(
            logbook.staticTexts["lineUp.noClip"].waitForExistence(timeout: Self.timeout * 2), "No word of a clip")
        testing("More Fixtures", "Add Fixture Clip to First Session")
        let place = logbook.buttons["lineUp.placeAtStart"]
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout), "Nothing to place the clip with")
        logbook.buttons["lineUp.done"].click()
        XCTAssertTrue(place.waitForNonExistence(timeout: Self.timeout), "Done left the controls")

        // The clip says it is not lined up, and its button goes back to the controls.
        app.typeKey("1", modifierFlags: .command)
        let clip = logbook.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")
        expect(clip, toContain: "Not lined up")
        let lineUp = logbook.buttons["logbook.clip.test-3s.mp4.lineUp"]
        reveal(lineUp)
        lineUp.click()
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout * 2), "Line Up… did not show the controls")

        // Placed at the start, the first lap's picture is there with the traces and the map.
        place.click()
        let start = logbook.staticTexts["lineUp.start"]
        expect(start, toRead: "Starts 0:00.000 into the session")
        XCTAssertTrue(
            logbook.buttons["analysis.picture.play"].waitForExistence(timeout: Self.timeout), "No picture")
        for panel in ["analysis.delta", "analysis.map"] {
            XCTAssertTrue(
                logbook.descendants(matching: .any).matching(identifier: panel).firstMatch.exists, "No \(panel)")
        }

        // A second, then one frame of the clip's own 30 a second; each is one step of Undo.
        let second = logbook.buttons["lineUp.later.second"]
        reveal(second)
        second.click()
        expect(start, toRead: "Starts 0:01.000 into the session")
        let frame = logbook.buttons["lineUp.later.frame"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: frame)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: Self.timeout), .completed, "No step of a frame")
        frame.click()
        expect(start, toRead: "Starts 0:01.033 into the session")
        XCTAssertTrue(undoRedoTitles().undo.contains("Nudge Clip"), "Undo names no nudge: \(undoRedoTitles().undo)")
        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "Starts 0:01.000 into the session")

        // Cleared, nothing places it; Undo brings the line-up back.
        let clear = logbook.buttons["lineUp.clear"]
        reveal(clear)
        clear.click()
        XCTAssertTrue(place.waitForExistence(timeout: Self.timeout), "Clear Line-Up left the clip placed")
        app.typeKey("z", modifierFlags: .command)
        expect(start, toRead: "Starts 0:01.000 into the session")

        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")
        expect(clip, toContain: "Lined up by hand")
    }
}
