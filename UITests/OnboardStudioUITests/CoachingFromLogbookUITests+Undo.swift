import XCTest

extension CoachingFromLogbookUITests {
    @MainActor var sessionRows: XCUIElementQuery {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes)
    }

    /// #937: Undo in the Coaching window is of the session it shows. Closed and opened on another, it has none of the
    /// first's, whose choice would be taken back unseen.
    @MainActor
    func testUndoIsOfTheSessionOnShow() throws {
        selectTheCoachingSession(visits: 2)
        pressCoach()
        let coaching = app.windows["Coaching"]
        let headline = app.staticTexts["coaching.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "No coaching reading")
        choosePopUpItem("Fastest rolling lap", in: app.popUpButtons["coaching.reference"])
        expect(headline, toContain: "the rolling lap", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Change Coaching Reference")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(coaching.waitForNonExistence(timeout: Self.timeout))

        menu("Window", "Logbook")
        sessionRows.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        pressCoach()
        expect(headline, toContain: "your session best", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo", "The other session's step can be taken back from here")
        app.typeKey("z", modifierFlags: .command)

        // The first session is as it was left.
        menu("Window", "Logbook")
        sessionRows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        pressCoach()
        expect(headline, toContain: "the rolling lap", settled: true)
    }
}
