import XCTest

/// The attribute window, for every test that opens it.
extension OnboardStudioUITestCase {
    /// Waits for the attribute window, whose sidebar is how its scope is chosen.
    func expectAttributeWindow() {
        let sidebar = app.descendants(matching: .any).matching(identifier: "attributes.scope").firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: Self.timeout), "The attribute window did not open")
    }

    /// Selects a data file just added and waits until it follows the Logbook's mapping of its session (#933):
    /// what opens the attribute window opens it on the session from then on.
    func selectFollowingData(_ label: String = "racerender-basic") {
        sidebarInput(label).click()
        let follows = app.staticTexts["attributes.followsLogbook"]
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout * 2), "“\(label)” does not follow the Logbook")
    }

    /// Points the attribute window at a level or a data file (#200, #932), found by identifier.
    func chooseScope(_ label: String) {
        let identifier =
            switch label {
            case "All Sessions": "attributes.scope.global"
            case "This Car": "attributes.scope.car"
            case "This Session": "attributes.scope.session"
            case "This Video": "attributes.scope.project"
            default: "attributes.scope.input.\(label)"
            }
        let row = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No scope “\(label)” in the attribute window")
        row.click()
    }

    /// Types the column an attribute is read from. A field rather than a pop-up because a list of
    /// forty columns is not something to hunt through, and because a menu that long scrolls its
    /// items out of the accessibility tree (#195).
    func setSource(of attribute: String, to column: String) {
        let field = app.textFields["attribute.\(attribute).source"]
        XCTAssertTrue(field.waitForExistence(timeout: Self.timeout), "No source field for \(attribute)")
        reveal(field)
        field.click()
        app.typeKey("a", modifierFlags: .command)
        field.typeText(column + "\n")
    }

    /// The fixtures into an empty Logbook, all in "Test Car" when `car` says so.
    @MainActor
    func addTheFixtureDay(inTestCar car: Bool = true) {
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
    func mapAttributes(ofSessionFrom file: String) {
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
}
