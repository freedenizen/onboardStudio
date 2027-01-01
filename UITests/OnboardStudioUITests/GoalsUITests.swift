import XCTest

// ci-shard: 3
/// J64: set a goal and follow it (#461). A lap time set on a circuit's card says how far there is
/// to go, is drawn on Trends, and can be removed and brought back with Undo; one already met is
/// listed on the Season as reached.
final class GoalsUITests: OnboardStudioUITestCase {
    private var sidebar: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
    }
    private var firstGoal: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "circuit.goal.1").firstMatch
    }

    /// Add Goal… on the card, a lap time typed, Add Goal.
    @MainActor
    private func addLapGoal(_ time: String) {
        app.buttons["circuit.goal.add"].click()
        let field = app.textFields["goal.target"]
        XCTAssertTrue(field.isReady(within: Self.timeout), "No goal editor")
        field.click()
        field.typeText(time)
        app.buttons["goal.addButton"].click()
        XCTAssertTrue(field.waitForNonExistence(timeout: Self.timeout), "The editor stayed open")
    }

    /// #711: a click on a button leaves the keyboard where it was. From the session's Car field,
    /// Add Goal… gave it back to that field once its popover had gone, with the text selected, and
    /// the next key retyped the car.
    @MainActor
    func testClosingTheGoalEditorDoesNotLeaveTheCarToBeRetyped() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        app.buttons["trackday.done"].click()
        let sonoma = sidebar.staticTexts["Sonoma Raceway"]
        XCTAssertTrue(sonoma.isReady(within: Self.timeout), "No Sonoma Raceway in the sidebar")
        sonoma.click()

        // A session chosen, and its car typed.
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No sessions at the circuit")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        let car = app.textFields["logbook.detail.car"]
        XCTAssertTrue(car.isReady(within: Self.timeout), "No Car field for the session")
        car.click()
        car.typeText("Test Car\n")
        expect(car, toRead: "Test Car", settled: true)

        // The keyboard in that field, then the goal editor opened and closed without a goal.
        car.click()
        app.buttons["circuit.goal.add"].click()
        let target = app.textFields["goal.target"]
        XCTAssertTrue(target.waitForExistence(timeout: Self.timeout), "No goal editor")
        target.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(target.waitForNonExistence(timeout: Self.timeout), "The editor stayed open")

        // A key pressed now goes to the sessions, not over the car's name.
        app.typeText("z")
        expect(car, toRead: "Test Car", settled: true)
    }

    @MainActor
    func testALapTimeGoalIsFollowedOnTheCardTrendsAndSeason() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        app.buttons["trackday.done"].click()
        let sonoma = sidebar.staticTexts["Sonoma Raceway"]
        XCTAssertTrue(sonoma.isReady(within: Self.timeout), "No Sonoma Raceway in the sidebar")
        sonoma.click()
        XCTAssertTrue(app.buttons["circuit.goal.add"].waitForExistence(timeout: Self.timeout), "No Add Goal…")

        // Quicker than the fixtures' best there: how far is left.
        addLapGoal("0:00.50")
        XCTAssertTrue(firstGoal.isThere(within: Self.timeout), "The goal is not on the card")
        expect(firstGoal, toContain: "0:00.50 lap")
        expect(firstGoal, toContain: "to go", settled: true)

        // Trends draws it, and says so.
        app.typeKey("2", modifierFlags: .command)
        let caption = app.staticTexts["logbook.trends.goal"]
        XCTAssertTrue(caption.isThere(within: Self.timeout), "Trends does not show the goal")
        expect(caption, toContain: "0:00.50 lap", settled: true)
        app.typeKey("1", modifierFlags: .command)

        // Removed, and back with Undo.
        XCTAssertTrue(firstGoal.waitForExistence(timeout: Self.timeout))
        app.buttons["circuit.goal.remove.1"].click()
        XCTAssertTrue(firstGoal.waitForNonExistence(timeout: Self.timeout), "The goal was not removed")
        menu("Edit", "Undo Remove Goal")
        XCTAssertTrue(firstGoal.waitForExistence(timeout: Self.timeout), "Undo did not bring the goal back")

        // Slower than the best there: reached already, and the Season lists it.
        addLapGoal("0:01.00")
        let second = app.descendants(matching: .any).matching(identifier: "circuit.goal.2").firstMatch
        XCTAssertTrue(second.isThere(within: Self.timeout))
        expect(second, toContain: "Reached on", settled: true)
        app.typeKey("3", modifierFlags: .command)
        // It was reached in the year its file says. The page opens on the newest, which is today's where the fixtures with
        // no date of their own are files of today, as on CI (#1087).
        choosePopUpItem("2026", in: app.popUpButtons["logbook.season.year"])
        let reached = app.descendants(matching: .any).matching(identifier: "logbook.season.goals").firstMatch
        XCTAssertTrue(reached.isThere(within: Self.timeout), "The Season does not list the goal reached")
    }
}
