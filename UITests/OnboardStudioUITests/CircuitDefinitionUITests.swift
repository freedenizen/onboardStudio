import XCTest

// ci-shard: 5
/// J97: a circuit's track definition handed on and taken from a file (#934), from its card and from File. Its line is
/// exported, taken away, and comes back with the file; each is said first, and is one step of Undo.
final class CircuitDefinitionUITests: CircuitTimingTestCase {
    private let circuit = "Thunderhill Raceway Park"
    private let none = "No start/finish line yet; sectors: 3, of equal length."

    @MainActor
    private func chooseOnTheCard(_ item: String) {
        let more = app.menuButtons["circuit.card.more"]
        XCTAssertTrue(more.waitForExistence(timeout: Self.timeout), "No More menu on the card")
        more.click()
        let item = more.menus.menuItems[item]
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "The menu has no such item")
        item.click()
    }

    /// Waits for the question, whose words have `text` in them, and presses `button`.
    @MainActor
    private func answer(_ question: String, saying text: String, with button: String) {
        let alert = app.windows.sheets.containing(.button, identifier: button).firstMatch
        let answer = app.windows.buttons[button].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: Self.timeout), "\(question) is not asked")
        let words = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text)
        XCTAssertTrue(
            alert.staticTexts.matching(words).firstMatch.waitForExistence(timeout: Self.timeout),
            "The question does not say “\(text)”")
        answer.click()
        XCTAssertTrue(answer.waitForNonExistence(timeout: Self.timeout), "\(question) is still asked")
    }

    /// Gives the circuit a line from its card, which times the two sessions with no laps.
    @MainActor
    private func placeTheLine() {
        app.links["circuit.card.startFinish"].click()
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "No line was placed")
        pressDone()
    }

    @MainActor
    func testACircuitsLineIsExportedRemovedAndImported() throws {
        showTheCircuit()
        XCTAssertEqual(card.label, none)
        expectMenu("circuit.card.more", isNamed: "More for This Circuit")
        placeTheLine()
        let placed = NSPredicate(format: "label != %@", none)
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: placed, object: card)], timeout: Self.timeout),
            .completed, "The card does not say there is a line")
        let withALine = card.label

        chooseOnTheCard("Export Track Definition…")
        let message = app.staticTexts["logbook.message"]
        expect(message, toRead: "Exported \(circuit).")

        // Its sessions keep their laps, and it is asked all the same: it takes something away.
        let kept = "Sessions the line timed keep their laps"
        chooseOnTheCard("Remove Start/Finish and Sectors")
        answer("Remove", saying: kept, with: "Cancel")
        XCTAssertEqual(card.label, withALine, "Cancel removed the line")
        chooseOnTheCard("Remove Start/Finish and Sectors")
        answer("Remove", saying: kept, with: "Remove")
        expect(card, toRead: none)
        expect(message, toRead: "\(circuit) has no line and sectors of its own.")

        menu("File", "Import Track Definition for \(circuit)…")
        // The line is where it was, so the sessions it timed are timed by it already.
        expect(card, toRead: withALine)
        expect(message, toRead: "Imported the track definition of \(circuit).")
        menu("Edit", "Undo Import Track Definition")
        expect(card, toRead: none)
        menu("Edit", "Undo Remove Start/Finish and Sectors")
        expect(card, toRead: withALine)
    }

    /// The file's line times a session that has no laps: that is said, and Cancel leaves it.
    @MainActor
    func testAnImportThatTimesSessionsIsAskedAbout() throws {
        showTheCircuit()
        placeTheLine()
        chooseOnTheCard("Export Track Definition…")
        expect(app.staticTexts["logbook.message"], toRead: "Exported \(circuit).")
        // Once their files are read, or Undo has to wait for them.
        expectTimings(
            ["The circuit's line (\(circuit))", "The circuit's line (\(circuit))", "The file's laps"],
            "The line did not time the sessions")
        menu("Edit", "Undo Change Start/Finish")
        showTheCard()
        expect(card, toRead: none)

        chooseOnTheCard("Import Track Definition…")
        answer("Import", saying: "Times 2 sessions here; 1 keeps its file's laps.", with: "Cancel")
        XCTAssertEqual(card.label, none, "Cancel changed the circuit")
        chooseOnTheCard("Import Track Definition…")
        answer("Import", saying: "Times 2 sessions here; 1 keeps its file's laps.", with: "Import")
        expectTimings(
            ["The circuit's line (\(circuit))", "The circuit's line (\(circuit))", "The file's laps"],
            "The file's line did not time the sessions")
        menu("Edit", "Undo Import Track Definition")
        expectTimings(["Nothing yet", "Nothing yet", "The file's laps"], "Undo left the sessions timed")
    }

    /// A session that came in with no laps is given a line from the report that says so.
    @MainActor
    func testTheImportReportOpensTheSheetOnASessionWithNoLaps() throws {
        launch(logbook: true, extraArguments: Self.atFirstLogbookSize)
        expectLogbookAtFirstSize()
        testing("More Fixtures", "Add Fixture Day Timed by a Line")
        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "No import report")
        let set = app.buttons.matching(identifier: "trackday.startFinish")
        XCTAssertEqual(set.count, 2, "Not each session with no laps, and no other, offers it")
        reveal(set.firstMatch)
        set.firstMatch.click()
        XCTAssertTrue(summary.waitForNonExistence(timeout: Self.timeout), "The report is still there")
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not open")
        expect(outcome, toContain: "Click the track to place a start/finish line.")
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")
    }
}
