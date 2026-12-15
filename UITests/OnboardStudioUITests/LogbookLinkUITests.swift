import XCTest

// ci-shard: 3
/// J40: a data file added to a project is in the logbook too, without being asked (#349).
final class LogbookLinkUITests: OnboardStudioUITestCase {
    @MainActor
    func testADataFileAddedToAProjectIsEnteredInTheLogbook() throws {
        launch()
        addFixtureData()
        expectStatus(containing: "in the logbook")

        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout), "The logbook is still empty")
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "Not one session")
        // The same file added again is the same entry, not a second one. It is taken out of the
        // project first: a project refuses a file it already has (#892), and Undo of the project's
        // step leaves the Logbook's entry where it is.
        app.typeKey("w", modifierFlags: .command)
        menu("Edit", "Undo Add Data")
        XCTAssertTrue(
            sidebarInput("racerender-basic").waitForNonExistence(timeout: Self.timeout), "Undo left the file")
        testing("Add Fixture Data (RaceRender)")
        // Found, not entered again and not asked about (#841): the status line says so.
        expectStatus(containing: "racerender-basic.csv is already in the logbook")
        menu("Window", "Logbook")
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout))
        let still = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [still], timeout: Self.timeout), .completed, "Entered twice")
    }
}
