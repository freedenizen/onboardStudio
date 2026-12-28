import XCTest

// ci-shard: 3
/// J96: divide a circuit's laps by gates of the driver's own (#934), from a session its file times. The session keeps
/// its laps, and the change is one step of Undo.
final class CircuitSectorsUITests: CircuitTimingTestCase {
    private func gate(_ number: Int) -> XCUIElement {
        app.descendants(matching: .any)["startFinish.gate.\(number)"].firstMatch
    }

    private var lapsAreTheFiles: String { "The file's laps" }

    /// Opens the sheet on the session its file times, which is the only one with laps.
    @MainActor
    private func openTheSheet() {
        showTheSessions()
        let index = (0..<3).first { index in
            choose(index)
            return text(of: timing) == lapsAreTheFiles
        }
        XCTAssertNotNil(index, "No session is timed by its file")
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
    }

    /// Waits until gate `number` says it is somewhere else than `label`, or there again.
    @MainActor
    private func expectGate(
        _ number: Int, at label: String, isThere: Bool = true, _ message: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let predicate = NSPredicate(format: isThere ? "label == %@" : "label != %@", label)
        let moved = XCTNSPredicateExpectation(predicate: predicate, object: gate(number))
        XCTAssertEqual(
            XCTWaiter().wait(for: [moved], timeout: Self.timeout), .completed,
            "\(message): \(gate(number).label)", file: file, line: line)
    }

    @MainActor
    func testACircuitsGatesDivideItsLapsUntilUndone() throws {
        showTheCircuit()
        XCTAssertEqual(card.label, "No start/finish line yet; sectors: 3, of equal length.")
        let frame = app.windows["Logbook"].frame
        openTheSheet()
        expect(outcome, toContain: "This session's laps stay as they are: ")

        // Gates begin where the three sectors did.
        choose("Gates I Place", inPopUpShowing: "Equal Distances")
        XCTAssertTrue(gate(2).waitForExistence(timeout: Self.timeout), "No gates where the sectors begin")
        XCTAssertFalse(gate(3).exists, "Three sectors have more than two gates")
        expect(outcome, toContain: "This session's laps stay as they are, split into 3 sectors.")
        XCTAssertTrue(others.waitForExistence(timeout: Self.timeout), "The other sessions are not said")
        XCTAssertTrue(
            done.isHittable && done.frame.maxY <= app.windows["Logbook"].frame.maxY,
            "Done is off the bottom of a 620-point Logbook: \(done.frame) in \(app.windows["Logbook"].frame)")

        // One at the dot, early in the lap, is the first of three.
        let second = gate(1).label.replacingOccurrences(of: "Gate 1,", with: "Gate 2,")
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.addGate"].click()
        XCTAssertTrue(gate(3).waitForExistence(timeout: Self.timeout), "No gate was added")
        expectGate(2, at: second, "The gates are not numbered as they are driven")
        expect(outcome, toContain: "split into 4 sectors.", settled: true)

        // The arrow keys move the one last clicked, and Undo puts it back.
        let added = gate(1).label
        gate(1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        expectGate(1, at: added, "A click on a gate moved it")
        app.typeKey(.upArrow, modifierFlags: [])
        expectGate(1, at: added, isThere: false, "The arrow key did not move the gate")
        menu("Edit", "Undo Move Gate")
        expectGate(1, at: added, "Undo Move Gate did not put the gate back")

        // Removed, and back with Undo.
        let remove = app.buttons["startFinish.removeGate.1"]
        reveal(remove)
        remove.click()
        XCTAssertTrue(gate(3).waitForNonExistence(timeout: Self.timeout), "Remove left the gate")
        menu("Edit", "Undo Remove Gate")
        expectGate(1, at: added, "Undo Remove Gate did not put the gate back")
        expect(outcome, toContain: "split into 4 sectors.", settled: true)

        // Done splits the session and leaves its laps.
        pressDone()
        expect(timing, toRead: lapsAreTheFiles, settled: true)
        XCTAssertEqual(app.windows["Logbook"].frame, frame, "Splitting the session changed the window")
        showTheCard()
        expect(card, toRead: "No start/finish line yet; sectors: by 3 gates.")
        openTheSheet()
        expectGate(1, at: added, "Reopened, the gate is not where it was placed")
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        menu("Edit", "Undo Change Sectors")
        showTheCard()
        expect(card, toRead: "No start/finish line yet; sectors: 3, of equal length.")
    }
}
