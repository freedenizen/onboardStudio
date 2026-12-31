import XCTest

// ci-shard: 2
/// J39: record a session's conditions — weather, track, air, tyres, setup and notes, kept with
/// the entry and shown in the table (#348).
final class LogbookConditionsUITests: OnboardStudioUITestCase {
    /// The fixtures in the Logbook, the first session chosen; returns the table.
    @MainActor
    private func chooseASession() -> XCUIElement {
        launch()
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout))
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()

        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.isThere(within: Self.timeout), "No Logbook window")
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 0"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "No sessions listed")
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        return table
    }

    @MainActor
    func testConditionsAreKeptWithTheSession() throws {
        let table = chooseASession()

        // Weather from a pop-up, tyres as text committed with Return.
        let weather = app.popUpButtons["logbook.weather"]
        XCTAssertTrue(weather.isThere(within: Self.timeout), "No conditions editor")
        choosePopUpItem("Sunny", in: weather)
        let tyres = app.textFields["logbook.tyres"]
        // Each field is named by the word beside it: its hint is no name, and goes once it is typed in (#1030).
        for (identifier, name) in [("tyres", "Tyres"), ("setup", "Changes"), ("notes", "Notes")] {
            expect(app.textFields["logbook.\(identifier)"], isNamedOnce: name)
        }
        // Clear of the buttons under the detail before it is clicked.
        reveal(tyres)
        tyres.click()
        tyres.typeText("RE-71RS\n")
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "Sunny"), object: weather)
        XCTAssertEqual(
            XCTWaiter().wait(for: [saved], timeout: Self.timeout), .completed, weather.value as? String ?? "")

        // The table's Conditions column says so, and it survives closing and reopening the window.
        let summary = app.staticTexts["Sunny · RE-71RS"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout), "The table does not show the conditions")
        app.typeKey("w", modifierFlags: .command)
        menu("Window", "Logbook")
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["Sunny · RE-71RS"].isThere(within: Self.timeout), "Not kept")
    }

    /// #1055: with the keyboard still in Tyres, ⌘Z took the session's tyres back and the field went on showing the new
    /// ones, which leaving it wrote again. And Escape, new in these fields, abandons what is typed.
    @MainActor
    func testUndoHoldsInAFieldOfTheConditions() throws {
        _ = chooseASession()
        let tyres = app.textFields["logbook.tyres"]
        XCTAssertTrue(tyres.isThere(within: Self.timeout), "No Tyres field")
        reveal(tyres)
        typeOver(tyres, "RE-71RS", "Tyres")
        tyres.typeText("\n")
        // The session itself is read from the table's Conditions column.
        let old = app.staticTexts["RE-71RS"]
        let new = app.staticTexts["A052"]
        XCTAssertTrue(old.waitForExistence(timeout: Self.timeout), "Return did not write the tyres")
        typeOver(tyres, "A052", "Tyres")
        tyres.typeText("\n")
        XCTAssertTrue(new.waitForExistence(timeout: Self.timeout), "Return did not write the new tyres")
        expectEditMenu(undo: "Undo Change Conditions", redo: "Redo", "After Return")

        expectKeyboardFocus(in: tyres, "Tyres, after Return,")
        app.typeKey("z", modifierFlags: .command)
        expect(tyres, toRead: "RE-71RS", settled: true)
        XCTAssertTrue(old.waitForExistence(timeout: Self.timeout), "⌘Z did not take the session's tyres back")
        expectEditMenu(undo: "Undo Change Conditions", redo: "Redo Change Conditions", "After ⌘Z")

        // Left for another field: nothing is written again, or Redo would have gone.
        let notes = app.textFields["logbook.notes"]
        reveal(notes)
        notes.click()
        expectKeyboardFocus(in: notes, "Notes")
        expectEditMenu(undo: "Undo Change Conditions", redo: "Redo Change Conditions", "With Tyres left")
        XCTAssertTrue(old.exists, "Leaving Tyres lost the words Undo had put back")
        XCTAssertFalse(new.exists, "Leaving Tyres wrote what Undo had taken back")

        reveal(tyres)
        typeOver(tyres, "Nope", "Tyres")
        app.typeKey(.escape, modifierFlags: [])
        expect(tyres, toRead: "RE-71RS", settled: true)
        expectEditMenu(undo: "Undo Change Conditions", redo: "Redo Change Conditions", "After Escape")
        XCTAssertTrue(old.exists, "Escape changed the session's tyres")
        XCTAssertFalse(app.staticTexts["Nope"].exists, "Escape wrote what was typed")

        menu("Edit", "Redo Change Conditions")
        expect(tyres, toRead: "A052", settled: true)
        XCTAssertTrue(new.waitForExistence(timeout: Self.timeout), "Redo did not bring the tyres back")

        // A weather chosen while tyres are being typed: Return writes them, and not the conditions as they had been.
        typeOver(tyres, "R888R", "Tyres")
        choosePopUpItem("Sunny", in: app.popUpButtons["logbook.weather"])
        // A pop-up leaves the keyboard where it was; where it does not, leaving the field has written the tyres.
        if hasKeyboardFocus(tyres) { tyres.typeText("\n") }
        XCTAssertTrue(
            app.staticTexts["Sunny · R888R"].waitForExistence(timeout: Self.timeout),
            "Return lost the weather or the tyres")
    }

    /// #1058: a weather chosen while the session's car, or its driver, is being typed. Return writes what was typed,
    /// and put the weather back to what it was when the last letter went in.
    @MainActor
    func testReturnInASessionsCarAndDriverKeepsTheWeather() throws {
        _ = chooseASession()
        let weather = app.popUpButtons["logbook.weather"]
        for (identifier, words, chosen) in [("car", "Club Racer", "Sunny"), ("driver", "Sam", "Overcast")] {
            let field = app.textFields["logbook.detail.\(identifier)"]
            XCTAssertTrue(field.isThere(within: Self.timeout), "No \(identifier) field")
            reveal(field)
            typeOver(field, words, "The \(identifier)")
            choosePopUpItem(chosen, in: weather)
            expect(weather, toContain: chosen, settled: true)
            expectReturnToWrite(in: field, "The \(identifier), with a weather chosen,", over: "Undo Change Conditions")
            expect(field, toRead: words)
            expect(weather, toContain: chosen)
        }
    }
}
