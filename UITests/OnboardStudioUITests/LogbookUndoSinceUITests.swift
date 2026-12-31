import XCTest

// ci-shard: 4
/// J60: what Edit ▸ Undo in the Logbook takes back is the edit it names, and not what was written on the session since
/// in another window (#1076).
final class LogbookUndoSinceUITests: OnboardStudioUITestCase {
    @MainActor
    func testUndoOfTheCarLeavesTheCornerMarkedInCoachingSince() throws {
        selectTheCoachingSession()
        let car = app.textFields["logbook.detail.car"]
        XCTAssertTrue(car.waitForExistence(timeout: Self.timeout), "No Car field")
        let before = car.value as? String ?? ""
        car.click()
        car.typeKey("a", modifierFlags: .command)
        car.typeText("Typed Car\r")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Change Car")

        // In Coaching, a corner of the slow lap is marked. That is no step of the Logbook's Undo.
        pressCoach()
        let headline = app.staticTexts["coaching.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "No coaching reading")
        choosePopUpItem("Lap 2 — 0:44.60", in: app.popUpButtons["coaching.lap"])
        expect(headline, toContain: "Lap 2 ", settled: true)
        app.buttons["coaching.showMe.1"].click()
        let mark = app.popUpButtons["coaching.trafficMark"]
        XCTAssertTrue(mark.isThere(within: Self.timeout), "No detail of the corner")
        choosePopUpItem("Held Up by Traffic", in: mark)
        expect(headline, toContain: "held up by traffic", settled: true)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.windows["Coaching"].waitForNonExistence(timeout: Self.timeout))

        menu("Window", "Logbook")
        menu("Edit", "Undo Change Car")
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", before), object: car)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: Self.timeout), .completed, "The car did not go back")

        // The same lap, with its corner still marked.
        pressCoach()
        expect(headline, toContain: "held up by traffic", settled: true)
    }

    /// The Logbook at launch, a day added, and the coaching fixture's session selected by its file name.
    @MainActor
    private func selectTheCoachingSession() {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.isReady(within: Self.timeout))
        search.click()
        search.typeText("coaching-laps")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let narrowed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [narrowed], timeout: Self.timeout), .completed, "Search did not narrow")
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
    }

    @MainActor
    private func pressCoach() {
        let coach = app.buttons["logbook.coach"]
        XCTAssertTrue(coach.isReady(within: Self.timeout), "No Coach… in the detail")
        coach.click()
        showAllCorners()
    }
}
