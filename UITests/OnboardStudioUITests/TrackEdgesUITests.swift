import XCTest

// ci-shard: 3
/// J87: look at a circuit's edges on its aerial photo and put one right from the keyboard (#918). The edges
/// are measured by themselves once the photo is there; the invented photo's road runs under the fixture's laps,
/// with two shadows and one piece of other tarmac that the measuring cannot be sure beside.
final class TrackEdgesUITests: OnboardStudioUITestCase {
    /// The card's line about the edges.
    private var line: XCUIElement { app.descendants(matching: .any)["circuit.card.edges"].firstMatch }
    private var count: XCUIElement { app.staticTexts["edges.count"] }
    private var selection: XCUIElement { app.staticTexts["edges.selection"] }

    /// The fixture session at Thunderhill entered in a Logbook of the default size, and the circuit's card on
    /// show with its edges measured.
    @MainActor
    private func showThunderhill() {
        // Every session counts as new: added after the photos began.
        launch(logbook: true, extraArguments: ["-fetchAerialPhotos", "YES", "-aerialSince", "1"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.waitForExistence(timeout: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout * 3), "The edges were not measured by themselves")
        expect(line, toContain: "measured from the aerial photo; 3 stretches to check")
    }

    /// Next, until a place on the stretch it goes to is selected.
    @MainActor
    private func goToTheNextStretch() {
        app.buttons["edges.next"].click()
        XCTAssertTrue(selection.waitForExistence(timeout: Self.timeout), "Next selected no place on an edge")
        expect(selection, toContain: "to check")
    }

    /// Metres from the line to the selected place: "Left edge, 72 m into the lap: 5.50 m from the line, to check",
    /// or "…: 18.0 ft from the line…" on a Mac set to US units, as CI's runners are.
    private func offset() -> Double? {
        text(of: selection).components(separatedBy: ": ").last.flatMap { words in
            Double(words.prefix { $0.isNumber || $0 == "." }).map { words.contains(" ft from") ? $0 * 0.3048 : $0 }
        }
    }

    /// What two readings can be off by between them: each is said to a tenth of a foot at the least.
    private static let rounding = 0.04

    @MainActor
    func testAStretchIsPutRightFromTheKeyboardUntilUndone() throws {
        showThunderhill()
        app.buttons["circuit.card.trackEdges"].click()
        XCTAssertTrue(count.waitForExistence(timeout: Self.timeout * 2), "The sheet did not get to the edges")
        expect(count, toRead: "3 stretches to check")
        XCTAssertTrue(app.descendants(matching: .any)["edges.map"].exists, "The sheet shows no photo")
        for side in ["left", "right"] {
            XCTAssertTrue(
                app.descendants(matching: .any)["edges.edge.\(side)"].exists, "No \(side) edge for VoiceOver")
        }
        let window = app.windows["Logbook"]
        XCTAssertTrue(
            app.buttons["edges.done"].isHittable && app.buttons["edges.done"].frame.maxY <= window.frame.maxY,
            "Done is off the bottom of the Logbook: \(app.buttons["edges.done"].frame) in \(window.frame)")

        // The up arrow moves the edge out by a quarter of a metre, and by a whole one with Shift; a stretch
        // that has been moved has been looked at.
        goToTheNextStretch()
        let before = try XCTUnwrap(offset(), "The selection says no distance: \(text(of: selection))")
        app.typeKey(.upArrow, modifierFlags: [])
        expect(count, toRead: "2 stretches to check")
        XCTAssertEqual(offset() ?? 0, before + 0.25, accuracy: Self.rounding, "The up arrow did not move the edge out")
        app.typeKey(.downArrow, modifierFlags: .shift)
        XCTAssertEqual(offset() ?? 0, before - 0.75, accuracy: Self.rounding, "Shift-down did not move it in a metre")

        // The next one is right as it is, and that can be undone.
        goToTheNextStretch()
        app.buttons["edges.looksRight"].click()
        expect(count, toRead: "1 stretch to check")
        menu("Edit", "Undo Confirm Edge")
        expect(count, toRead: "2 stretches to check")

        app.buttons["edges.done"].click()
        XCTAssertTrue(count.waitForNonExistence(timeout: Self.timeout), "Done left the sheet up")
        expect(line, toContain: "adjusted by hand; 2 stretches to check")
        menu("Edit", "Undo Edit Track Edges")
        expect(line, toContain: "measured from the aerial photo; 3 stretches to check")
    }

    /// From the Session menu: the edges taken away stay away, until Undo.
    @MainActor
    func testEdgesRemovedStayAwayUntilUndone() throws {
        showThunderhill()
        menu("Session", "Track Edges…")
        XCTAssertTrue(count.waitForExistence(timeout: Self.timeout * 2), "Session ▸ Track Edges… opened no sheet")
        app.buttons["edges.remove"].click()
        XCTAssertTrue(
            app.staticTexts["edges.notice"].waitForExistence(timeout: Self.timeout),
            "The sheet does not say that what is left is an estimate")
        app.buttons["edges.done"].click()
        XCTAssertTrue(count.waitForNonExistence(timeout: Self.timeout), "Done left the sheet up")
        XCTAssertTrue(line.waitForNonExistence(timeout: Self.timeout), "The card still says there are edges")
        menu("Edit", "Undo Edit Track Edges")
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "Undo did not bring the edges back")
        expect(line, toContain: "3 stretches to check")
    }
}
