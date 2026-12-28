import XCTest

// ci-shard: 4
/// J95: give a circuit its start/finish line from its card, and move it from a session (#934). Two sessions whose
/// loggers counted no laps are timed by it, a third keeps its file's laps, and each is one step of Undo.
final class CircuitTimingUITests: CircuitTimingTestCase {
    private let byCircuit = "The circuit's line (Thunderhill Raceway Park)"

    /// Puts the line at `place` along the drive on the map, and waits for what it would do.
    @MainActor
    private func placeALine(at place: CGFloat) {
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: place)
        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.isThere(within: Self.timeout), "No line was placed")
        expect(outcome, toContain: "This session: ")
        XCTAssertTrue(others.waitForExistence(timeout: Self.timeout), "The other sessions are not said")
    }

    @MainActor
    func testACircuitsLineTimesItsSessionsUntilUndone() throws {
        showTheCircuit()
        XCTAssertEqual(card.label, "No start/finish line yet; sectors: 3, of equal length.")
        let before = ["Nothing yet", "Nothing yet", "The file's laps"]
        expectTimings(before, "The sessions are not as they were added")

        // From the card: the circuit's line is chosen, with no other choice to make.
        showTheCard()
        let frame = app.windows["Logbook"].frame
        // A button drawn as a link is a link in the tree.
        app.links["circuit.card.startFinish"].click()
        XCTAssertTrue(outcome.isThere(within: Self.timeout * 2), "The sheet did not read the session")
        expect(outcome, toContain: "Click the track to place a start/finish line.", settled: true)
        placeALine(at: 0.1)
        expect(others, toContain: "Also times 1 other session here; 1 keeps its file's laps.")
        pressDone()
        expectTimings([byCircuit, byCircuit, "The file's laps"], "The line did not reach the sessions it should")
        showTheCard()
        XCTAssertEqual(card.label, "Start/finish line kept; sectors: 3, of equal length.")
        showTheSessions()

        // Moved from a session it times: the other one's laps change with it, in one step of Undo.
        let index = try XCTUnwrap(
            (0..<3).first { index in
                choose(index)
                return text(of: timing) == byCircuit
            }, "No session is timed by the circuit's line")
        choose(index)
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout * 2), "The circuit's line is not on the map")
        XCTAssertFalse(others.exists, "Other sessions are said to change before the line is moved")
        let kept = line.label
        placeALine(at: 0.4)
        XCTAssertNotEqual(line.label, kept, "The line did not move")
        expect(others, toContain: "Also times 1 other session here again; 1 keeps its file's laps.")
        pressDone()
        expectTheSummaryToLeaveTheLogbook(at: frame)
        let summary = app.staticTexts["logbook.circuitTiming.summary"]
        expect(summary, toContain: "2 sessions timed again. The best lap changed in 2", settled: true)
        app.buttons["logbook.circuitTiming.dismiss"].click()
        XCTAssertTrue(summary.waitForNonExistence(timeout: Self.timeout), "The bar was not dismissed")
        expectTimings([byCircuit, byCircuit, "The file's laps"], "The sessions are timed by something else")
        menu("Edit", "Undo Change Start/Finish")
        // The last one looked at may be the one its file times, which has no line on the map.
        choose(index)
        expect(timing, toRead: byCircuit)
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout * 2), "Undo took the circuit's line away")
        XCTAssertEqual(line.label, kept, "Undo did not put the circuit's line back")
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        menu("Edit", "Undo Change Start/Finish")
        expectTimings(before, "Undo did not leave the sessions as they were added")
        showTheCard()
        XCTAssertEqual(card.label, "No start/finish line yet; sectors: 3, of equal length.")
    }
}
