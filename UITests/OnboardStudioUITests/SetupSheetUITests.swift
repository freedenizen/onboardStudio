import XCTest

// ci-shard: 5
/// J75: note what was on the car (#559). A session's setup sheet takes pressures at each corner,
/// is kept with the car as a named setup, and a car's starting setup is what its next session has.
/// A setup written on the day after its sessions were brought in is noted on them too (#840).
final class SetupSheetUITests: OnboardStudioUITestCase {
    @MainActor
    func testASetupIsNotedSavedToTheCarAndUndone() throws {
        launch(logbook: true, extraArguments: ["-setupPressureUnit", "psi"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        let car = app.textFields["trackday.car"]
        if car.waitForExistence(timeout: Self.timeout) {
            car.click()
            car.typeText("Test Car")
            app.buttons["trackday.car.setButton"].click()
        }
        app.buttons["trackday.done"].click()

        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No session listed")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()

        let edit = app.buttons["logbook.editSetup"]
        XCTAssertTrue(edit.waitForExistence(timeout: Self.timeout), "No Edit Setup… in the session's conditions")
        reveal(edit)
        edit.click()
        let name = app.textFields["setup.name"]
        XCTAssertTrue(name.waitForExistence(timeout: Self.timeout), "No setup sheet")
        // Named by the words beside them, not left to their hints (#1030).
        XCTAssertEqual(name.label.isEmpty ? name.title : name.label, "Name", "The setup's name is not named once")
        let set = app.textFields["setup.tyres"]
        XCTAssertEqual(set.label.isEmpty ? set.title : set.label, "Set", "The tyre set is not named once")
        name.click()
        name.typeText("Base")
        for (corner, value) in [("Front Left", "30"), ("Front Right", "30"), ("Rear Left", "28"), ("Rear Right", "28")]
        {
            let field = app.textFields["setup.Cold Pressure, \(corner)"]
            field.click()
            field.typeText(value)
        }
        let save = app.buttons["setup.saveToCar"]
        XCTAssertTrue(save.isEnabled, "Save to Car is not offered for a named setup in a car")
        save.click()
        let starting = app.checkBoxes["setup.starting"]
        XCTAssertTrue(starting.waitForExistence(timeout: Self.timeout), "Not kept with the car")
        starting.click()
        app.buttons["setup.done"].click()

        let summary = app.staticTexts["logbook.setupSummary"]
        let noted = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "value CONTAINS 'Base · 30/28 psi cold' OR label CONTAINS 'Base · 30/28 psi cold'"),
            object: summary)
        XCTAssertEqual(XCTWaiter().wait(for: [noted], timeout: Self.timeout), .completed, text(of: summary))

        // One step of Undo, named for what it was.
        XCTAssertTrue(
            app.menuBarItems["Edit"].menus.menuItems["Undo Change Setup"].exists,
            "The sheet's values are not one step of Undo")
        menu("Edit", "Undo Change Setup")
        menu("Edit", "Undo Make Starting Setup")
        menu("Edit", "Undo Save Setup")
        let cleared = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS 'Not noted' OR label CONTAINS 'Not noted'"), object: summary)
        XCTAssertEqual(XCTWaiter().wait(for: [cleared], timeout: Self.timeout), .completed, text(of: summary))
    }

    /// The day brought in first and its setup written after (#840): the day's sheet offers to note
    /// it on the session there, on by default, and one Undo takes back the day's and the session's.
    @MainActor
    func testADaysSetupIsNotedOnTheSessionsAlreadyThere() throws {
        launch(logbook: true, extraArguments: ["-setupPressureUnit", "psi"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()

        let foldConditions = openTheDaysSetupSheet()
        let noteOnSessions = app.checkBoxes["setup.noteOnSessions"]
        XCTAssertTrue(noteOnSessions.waitForExistence(timeout: Self.timeout), "No offer to note it on the session")
        XCTAssertEqual("\(noteOnSessions.value ?? "")", "1", "The offer is not on by default")
        XCTAssertTrue(
            noteOnSessions.label.contains("the session of this day with no tyres or setup noted"),
            "Not one session: \(noteOnSessions.label)")
        let name = app.textFields["setup.name"]
        name.click()
        name.typeText("Base")
        for (corner, value) in [("Front Left", "30"), ("Front Right", "30"), ("Rear Left", "28"), ("Rear Right", "28")]
        {
            let field = app.textFields["setup.Cold Pressure, \(corner)"]
            field.click()
            field.typeText(value)
        }
        app.buttons["setup.done"].click()

        // The day's conditions folded, so the setup on show is the session's.
        foldConditions()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No session listed")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        let summary = app.staticTexts["logbook.setupSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout), "No setup in the session's detail")
        reveal(summary)
        expect(summary, toContain: "Base · 30/28 psi cold")

        // One step of Undo for the day and the session, and one of Redo.
        menu("Edit", "Undo Change Setup")
        expect(summary, toContain: "Not noted")
        menu("Edit", "Redo Change Setup")
        expect(summary, toContain: "Base · 30/28 psi cold")
    }

    /// Chooses the first track day in the sidebar, opens its Conditions and Notes and its setup
    /// sheet; returns what folds the conditions again.
    @MainActor
    private func openTheDaysSetupSheet() -> () -> Void {
        let day = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'logbook.day.'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: Self.timeout), "No track day in the sidebar")
        day.click()
        // By its word rather than its arrow: the heading is one control, 1 open and 0 folded.
        let heading = app.descendants(matching: .any).matching(identifier: "trackday.header.conditions").firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: Self.timeout), "No Conditions and Notes on the day")
        let word = heading.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: 34, dy: heading.frame.height / 2))
        if "\(heading.value ?? "")" != "1" { word.click() }
        let edit = app.buttons["logbook.editSetup"]
        XCTAssertTrue(edit.waitForExistence(timeout: Self.timeout), "No Edit Setup… in the day's conditions")
        reveal(edit)
        edit.click()
        XCTAssertTrue(app.textFields["setup.name"].waitForExistence(timeout: Self.timeout), "No setup sheet")
        return { [self] in
            MainActor.assumeIsolated { if "\(heading.value ?? "")" == "1" { word.click() } }
        }
    }
}
