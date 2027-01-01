import XCTest

// ci-shard: 4
/// J111: time a session in runs from the Logbook, with no video (#1021). The sheet suggests a start and a finish, says
/// which runs they give as one is moved, and Done and one Undo of the Logbook change the session's runs.
final class LogbookRunsUITests: OnboardStudioUITestCase {
    private var start: XCUIElement { app.descendants(matching: .any)["startFinish.start"] }
    private var finish: XCUIElement { app.descendants(matching: .any)["startFinish.finish"] }
    private var outcome: XCUIElement { app.staticTexts["startFinish.outcome"] }
    private var timing: XCUIElement { app.staticTexts["logbook.detail.timing"] }
    private var done: XCUIElement { app.buttons["startFinish.done"] }
    private var detail: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.detail").firstMatch
    }

    private let inRuns = "A start and a finish of its own"

    /// The Logbook at its default size with an autocross in it whose logger recorded no gates, chosen.
    @MainActor
    private func showTheSession() {
        launch(logbook: true, extraArguments: Self.atFirstLogbookSize)
        expectLogbookAtFirstSize()
        testing("More Fixtures", "Add Fixture Autocross Without Gates to Logbook")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        XCTAssertTrue(row.isReady(within: Self.timeout), "No session")
        start(of: row).click()
        XCTAssertTrue(timing.isThere(within: Self.timeout), "The detail does not say what times the session")
    }

    private var row: XCUIElement {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes).firstMatch
    }

    private func start(of row: XCUIElement) -> XCUICoordinate {
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
    }

    @MainActor
    private func openTheSheet() {
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
    }

    @MainActor
    private func choose(_ timing: String) {
        let picker = app.radioGroups["startFinish.timing"]
        XCTAssertTrue(picker.waitForExistence(timeout: Self.timeout), "No choice of laps or runs")
        picker.radioButtons[timing].click()
    }

    @MainActor
    private func pressDone() {
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: Self.timeout), .completed, "Done cannot be pressed")
        done.click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout * 2), "Done left the sheet up")
    }

    @MainActor
    func testASessionIsTimedInRunsFromTheLogbook() throws {
        showTheSession()
        openTheSheet()
        XCTAssertFalse(finish.exists, "A session with no gates opened in runs")

        // Runs: both lines are suggested in one step, and what they give is said.
        choose("Runs")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout), "No start suggested")
        XCTAssertTrue(finish.exists, "No finish suggested")
        expect(outcome, toContain: "3 runs, best ")
        expect(outcome, toContain: "Run 3 is a DNF.")
        XCTAssertTrue(app.staticTexts["startFinish.suggestion"].exists, "Nothing says the lines are suggested")
        XCTAssertFalse(app.popUpButtons["startFinish.sectorMode"].exists, "Sectors offered for runs")

        // The finish moved ten metres back along the track, by the keyboard: Space goes to it. The lines are no longer
        // the suggested ones, and the best is another.
        let (suggestedStart, suggestedFinish) = (start.label, finish.label)
        let suggestedOutcome = words(of: outcome)
        app.typeKey(" ", modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: .shift)
        let moved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", suggestedFinish), object: finish)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: Self.timeout), .completed, "The finish did not move")
        XCTAssertEqual(start.label, suggestedStart, "The start moved with it")
        XCTAssertTrue(
            app.staticTexts["startFinish.suggestion"].waitForNonExistence(timeout: Self.timeout),
            "A moved line is still said to be the suggested one")
        expect(outcome, toContain: "3 runs, best ")
        XCTAssertNotEqual(words(of: outcome), suggestedOutcome, "The best is said to be as it was")
        menu("Edit", "Undo Move Finish")
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", suggestedFinish), object: finish)
        XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: Self.timeout), .completed, "Undo left the finish there")
        expect(outcome, toRead: suggestedOutcome)

        // Fifty metres off the track, no run goes to it: that is said, and cannot be kept.
        app.typeKey(.rightArrow, modifierFlags: .shift)
        for _ in 0..<5 { app.typeKey(.downArrow, modifierFlags: .shift) }
        expect(outcome, toContain: "No run goes from this start to this finish")
        XCTAssertFalse(done.isEnabled, "Lines no run goes between can be kept")
        app.buttons["startFinish.suggest"].click()
        expect(outcome, toRead: suggestedOutcome)

        // Kept: the session has its runs, and one Undo takes them back.
        pressDone()
        expect(timing, toRead: inRuns)
        XCTAssertTrue(detail.staticTexts["Run 1"].waitForExistence(timeout: Self.timeout), "No runs listed")
        XCTAssertTrue(app.textFields["logbook.detail.course"].exists, "The runs are on no course")
        menu("Edit", "Undo Time in Runs")
        XCTAssertTrue(
            detail.staticTexts["Run 1"].waitForNonExistence(timeout: Self.timeout), "Undo did not take the runs back")
        menu("Edit", "Redo Time in Runs")
        expect(timing, toRead: inRuns)

        // Opened again, by its right-click menu, it has the lines it was given, and leaves them.
        start(of: row).rightClick()
        try XCTUnwrap(visibleMenuItem("Start/Finish and Sectors…"), "Not in the row's menu").click()
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
        XCTAssertTrue(finish.waitForExistence(timeout: Self.timeout), "The session's own lines are not there")
        XCTAssertEqual(finish.label, suggestedFinish, "The finish is not where it was kept")
        expect(outcome, toContain: "This session's runs stay as they are: 3 runs")
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        // And by the button beside what times it.
        let button = app.links["logbook.detail.startFinish"]
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No button beside what times the session")
        button.click()
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The button did not open the sheet")
        app.buttons["startFinish.cancel"].click()
    }
}
