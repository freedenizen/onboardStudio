import XCTest

// ci-shard: 2
/// J92: what a car's logger means, said once from the Logbook with no video open (#932). The columns
/// typed here are in no file: what is tested is which level a mapping is kept at and who follows it.
/// All Sessions is not written: that is this Mac's own Settings.
final class LogbookAttributesUITests: OnboardStudioUITestCase {
    private var throttle: XCUIElement { app.staticTexts["attribute.throttle"] }
    private var throttleSource: XCUIElement { app.textFields["attribute.throttle.source"] }
    private var explanation: XCUIElement { app.staticTexts["attributes.explanation"] }

    /// The fixtures into an empty Logbook, all in "Test Car" when `car` says so.
    @MainActor
    private func addTheFixtures(inTestCar car: Bool = true) {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        guard car else { return }
        let field = app.textFields["trackday.car"]
        XCTAssertTrue(field.isReady(within: Self.timeout), "The report does not ask for the car")
        field.click()
        field.typeText("Test Car")
        app.buttons["trackday.car.setButton"].click()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "trackday.car.set").firstMatch
                .waitForExistence(timeout: Self.timeout), "The car was not set")
        app.buttons["trackday.done"].click()
    }

    /// Finds the session of `file` in the Logbook, chooses it, and opens the window on it.
    @MainActor
    private func mapAttributes(ofSessionFrom file: String) {
        menu("Window", "Logbook")
        let search = app.windows["Logbook"].searchFields.firstMatch
        XCTAssertTrue(search.isReady(within: Self.timeout), "No search field")
        search.click()
        expectKeyboardFocus(in: search, "The search field")
        app.typeKey("a", modifierFlags: .command)
        app.typeText(file)
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let narrowed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(
            XCTWaiter().wait(for: [narrowed], timeout: Self.timeout), .completed, "Not one session from \(file)")
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(
            app.staticTexts["logbook.detail.laps"].waitForExistence(timeout: Self.timeout), "No session chosen")
        menu("Session", "Map Attributes…")
        expectAttributeWindow()
    }

    /// The window opens on the session's car; a column set there reaches another session of the car,
    /// which says where it comes from.
    @MainActor
    func testAColumnSetForTheCarReachesItsOtherSessions() throws {
        addTheFixtures()
        mapAttributes(ofSessionFrom: "coaching-laps")
        expect(explanation, toContain: "Every session in this car")
        setSource(of: "throttle", to: "wired_9")
        expect(throttle, toContain: "wired_9", settled: true)

        mapAttributes(ofSessionFrom: "racerender-basic")
        expect(explanation, toContain: "Every session in this car", settled: true)
        chooseScope("This Session")
        expect(explanation, toContain: "This session only")
        expect(throttle, toContain: "wired_9", settled: true)
        expect(throttle, toContain: "from this car")
        // Nothing of the session's own: the field says what it follows.
        expect(throttleSource, toRead: "", settled: true)
        XCTAssertEqual(throttleSource.placeholderValue, "Automatic (wired_9)")
    }

    /// A row set for one session is moved up to its car, and Undo in the same window takes back both
    /// halves of it.
    @MainActor
    func testARowIsMovedUpToTheCarAndTakenBack() throws {
        addTheFixtures()
        mapAttributes(ofSessionFrom: "coaching-laps")
        chooseScope("This Session")
        expect(explanation, toContain: "This session only")
        setSource(of: "throttle", to: "wired_7")
        expect(throttle, toContain: "wired_7")

        expectMenu("attribute.throttle.menu", isNamed: "Mapping of Throttle")
        let row = app.menuButtons["attribute.throttle.menu"]
        row.click()
        let move = row.menus.menuItems["Move to This Car"]
        XCTAssertTrue(move.isReady(within: Self.timeout), "The row cannot be moved to the car")
        move.click()
        expect(throttle, toContain: "from this car")
        expect(throttleSource, toRead: "")
        chooseScope("This Car")
        expect(throttleSource, toRead: "wired_7")

        menu("Edit", "Undo Change Attribute Mapping")
        expect(throttleSource, toRead: "")
        chooseScope("This Session")
        expect(throttleSource, toRead: "wired_7")
        // And the step before it: the column itself.
        menu("Edit", "Undo Change Attribute Mapping")
        expect(throttleSource, toRead: "")
    }

    /// The session being mapped is taken out of the Logbook: the window does not go on with another
    /// level. It asks for one, and Undo in the Logbook brings the session's back.
    @MainActor
    func testTheWindowAsksForALevelWhenTheOneOnShowHasGone() throws {
        addTheFixtures()
        mapAttributes(ofSessionFrom: "coaching-laps")
        chooseScope("This Session")
        expect(explanation, toContain: "This session only")

        menu("Window", "Logbook")
        menu("Session", "Remove from Logbook")
        menu("Window", "Attributes")
        let gone = app.staticTexts["Session Not in the Logbook"]
        XCTAssertTrue(gone.waitForExistence(timeout: Self.timeout), "The window does not say the session has gone")
        XCTAssertFalse(throttleSource.exists, "There are rows to edit with no level chosen")

        menu("Window", "Logbook")
        menu("Edit", "Undo Remove Session")
        menu("Window", "Attributes")
        expect(explanation, toContain: "This session only", settled: true)
        XCTAssertTrue(throttleSource.isThere(within: Self.timeout), "The session's rows did not come back")
    }

    /// From the report of an import, before any car is named: on the session itself, with the car's
    /// level dimmed. The import report is there with no video open.
    @MainActor
    func testTheImportReportOpensTheWindowOnTheSession() throws {
        addTheFixtures(inTestCar: false)
        let map = app.buttons["trackday.mapAttributes"].firstMatch
        XCTAssertTrue(map.isReady(within: Self.timeout), "No Map Attributes… beside an added file")
        map.click()
        expectAttributeWindow()
        expect(explanation, toContain: "This session only")
        let car = app.descendants(matching: .any).matching(identifier: "attributes.scope.car").firstMatch
        XCTAssertTrue(car.waitForExistence(timeout: Self.timeout), "The car's level is not listed")
        XCTAssertTrue(car.label.contains("No car named"), car.label)

        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "import.showAll").firstMatch
                .isThere(within: Self.timeout), "No import report without a video")
    }
}
