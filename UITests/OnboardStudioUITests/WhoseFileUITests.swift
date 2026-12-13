import XCTest

// ci-shard: 4
/// J84: a second logger's file added to a project is asked about, and kept with the session rather
/// than counted as one of its own (#841).
final class WhoseFileUITests: OnboardStudioUITestCase {
    @MainActor
    func testASecondLoggersFileIsKeptWithTheSession() throws {
        launch()
        // The first data file is entered as it always was, with no question.
        testing("Add Fixture Data (RaceChrono)")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "First file not listed")
        expectStatus(containing: "in the logbook")
        XCTAssertFalse(whoseFileAnswer("racechrono-v3.csv").exists, "Asked about the project's first file")

        // The second is asked about. Its clock ran months from the first's, so a new session is
        // proposed, under a car the sheet shows; Cancel adds nothing.
        let file = "racechrono-v3-noisy.csv"
        testing("Add Fixture Data (Noisy CAN)")
        let answer = whoseFileAnswer(file)
        XCTAssertTrue(answer.waitForExistence(timeout: Self.timeout), "Not asked whose the second file is")
        XCTAssertEqual(answer.value as? String, "New Session", "The clocks did not overlap")
        XCTAssertTrue(app.textFields["whoseFile.car.\(file)"].exists, "The new session's car is not shown")
        app.buttons["whoseFile.cancel"].click()
        XCTAssertTrue(answer.waitForNonExistence(timeout: Self.timeout), "Cancel did not close the sheet")
        XCTAssertFalse(sidebarInput("racechrono-v3-noisy").exists, "Cancel added the file")

        // Asked again, the user says it is this session's: it joins the project, not the Logbook's list.
        testing("Add Fixture Data (Noisy CAN)")
        answerWhoseFile(file, with: "This Session")
        XCTAssertTrue(sidebarInput("racechrono-v3-noisy").waitForExistence(timeout: Self.timeout), "Not added")
        expectStatus(containing: "as another logger of that session")

        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout), "The logbook is empty")
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let one = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [one], timeout: Self.timeout), .completed, "Not one session")

        // The session lists it as another logger; taking it off is a step of the Logbook's Undo.
        // A Logbook row is not hittable as an element: a click just inside it, as the other Logbook tests do.
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        // A link-styled button is a Link to XCUITest, so it is found by its identifier whatever its type.
        let remove = app.descendants(matching: .any).matching(identifier: "logbook.otherLogger.remove.\(file)")
            .firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: Self.timeout), "The session does not list its other logger")
        // Below the detail's fold, on this screen and on CI's.
        reveal(remove)
        XCTAssertTrue(remove.isHittable, "Remove from Session is out of view")
        remove.click()
        XCTAssertTrue(remove.waitForNonExistence(timeout: Self.timeout), "Not taken off the session")
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        let undo = edit.menus.menuItems["Undo Remove \(file) from Session"]
        XCTAssertTrue(undo.waitForExistence(timeout: Self.timeout), "Not a step of the Logbook's Undo")
        undo.click()
        XCTAssertTrue(remove.waitForExistence(timeout: Self.timeout), "Undo did not put it back")
    }
}
