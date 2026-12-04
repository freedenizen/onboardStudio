import XCTest

// ci-shard: 3
/// J83: add a turn the laps missed and move one they placed wrongly, on the map in Name Turns…
/// (#794). A click on the line adds a turn, a dragged marker moves along the line, the arrow keys
/// move the selected turn, a right-click removes an added one, Edit ▸ Undo takes each change back
/// while the sheet is open, and Done is one step of the Logbook's Undo.
final class TurnSettingUITests: OnboardStudioUITestCase {
    private var sidebar: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
    }

    private var fields: XCUIElementQuery {
        app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'turns.name.'"))
    }

    private var markers: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'turns.marker.'"))
    }

    private func marker(_ name: String) -> XCUIElement {
        app.descendants(matching: .any)["turns.marker.\(name)"]
    }

    private var setByHand: XCUIElement { app.descendants(matching: .any)["turns.setByHand"] }

    /// Opens the sheet from the card and waits for the lap to be read.
    @MainActor
    private func openTheSheet() {
        app.buttons["circuit.card.nameTurns"].click()
        XCTAssertTrue(
            app.textFields["turns.name.1"].waitForExistence(timeout: Self.timeout * 2),
            "The sheet has no field for turn 1")
    }

    @MainActor
    private func expectTurns(_ count: Int, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "count == \(count)")
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: fields)
        XCTAssertEqual(
            XCTWaiter.wait(for: [wait], timeout: Self.timeout), .completed,
            "\(message): \(fields.count) turns", file: file, line: line)
    }

    /// The fixture session entered in the Logbook, and its circuit chosen under Circuits.
    @MainActor
    private func showThunderhill() {
        launch(logbook: true)
        let logbook = app.windows["Logbook"]
        XCTAssertTrue(logbook.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        // The Logbook's default size, which fits CI's screen: the sheet has to fit it, buttons and
        // all. Window frames are kept in the real preferences, so the size is put back afterwards.
        let original = logbook.frame.size
        resize(logbook, to: CGSize(width: 1000, height: 620))
        addTeardownBlock { [self] in MainActor.assumeIsolated { resize(logbook, to: original) } }
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        // The synthetic laps placed at the catalogue's Thunderhill: two corners, counted 1 and 2.
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.waitForExistence(timeout: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
    }

    /// Set by hand, the sheet still fits the Logbook at its default size, and each added turn's
    /// field is named by the turn before it, not just "Added".
    @MainActor
    private func expectTheSheetFitsWithTwoTurnsAdded() {
        let done = app.buttons["turns.done"]
        XCTAssertTrue(
            done.isHittable && done.frame.maxY <= app.windows["Logbook"].frame.maxY,
            "Done is off the bottom of a 620-point Logbook: \(done.frame) in \(app.windows["Logbook"].frame)")
        // Each added turn's field is named by the turn before it, not just "Added".
        let addedFields = fields.allElementsBoundByIndex.map(\.label).filter { $0.hasPrefix("Added turn after") }
        XCTAssertEqual(Set(addedFields).count, 2, "The added turns' fields are not told apart: \(addedFields)")
    }

    /// Drags the window's lower right corner until it is `size`.
    @MainActor
    private func resize(_ window: XCUIElement, to size: CGSize) {
        guard window.exists, window.frame.size != size else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(
            forDuration: 0.3,
            thenDragTo: corner.withOffset(
                CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height)))
    }

    /// Metres into the lap, read from a marker's label: "Turn 1a, 412 metres into the lap, added".
    private func metres(of element: XCUIElement) -> Int? {
        guard let comma = element.label.range(of: ", ") else { return nil }
        return Int(element.label[comma.upperBound...].prefix { $0.isNumber })
    }

    /// A dragged marker moves along the line — turn 1, halfway toward `other` on the screen, where
    /// the line between them runs — and Edit ▸ Undo Move Turn puts it back.
    @MainActor
    private func dragTurnOne(toward other: XCUIElement) throws {
        let first = marker("1")
        let before = try XCTUnwrap(metres(of: first))
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let toward = CGVector(
            dx: (other.frame.midX - first.frame.midX) / 2, dy: (other.frame.midY - first.frame.midY) / 2)
        start.click(forDuration: 0.2, thenDragTo: start.withOffset(toward))
        XCTAssertNotEqual(metres(of: first), before, "Dragging turn 1 did not move it")
        menu("Edit", "Undo Move Turn")
        XCTAssertEqual(metres(of: first), before, "Undo Move Turn did not put turn 1 back")
    }

    @MainActor
    func testATurnAddedAndMovedOnTheMapIsKeptUntilUndone() throws {
        showThunderhill()
        openTheSheet()
        expectTurns(2, "The lap's two corners")
        XCTAssertTrue(marker("1").exists && marker("2").exists, "The map has no marker for each corner")
        XCTAssertFalse(setByHand.exists, "Naming alone said the turns were set")

        // The arrow keys move the selected turn along the lap, five metres a press and fifty with
        // Shift.
        let second = marker("2")
        let found = try XCTUnwrap(metres(of: second), "Turn 2 says nowhere on the lap")
        // Where turn 2 is on the screen now, not wherever it goes: a coordinate taken from an
        // element follows the element.
        let window = app.windows["Logbook"]
        let foundAt = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(
                CGVector(dx: second.frame.midX - window.frame.minX, dy: second.frame.midY - window.frame.minY))
        foundAt.click()
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertEqual(metres(of: second), found + 5, "The arrow key did not move turn 2 on along the lap")
        app.typeKey(.rightArrow, modifierFlags: .shift)
        app.typeKey(.rightArrow, modifierFlags: .shift)
        XCTAssertEqual(metres(of: second), found + 105, "Shift-arrow did not move turn 2 fifty metres")
        XCTAssertTrue(setByHand.waitForExistence(timeout: Self.timeout), "A moved turn did not set the turns")

        // A click on the line where turn 2 was adds a turn there, named after the one before it.
        foundAt.click()
        expectTurns(3, "A click on the line added no turn")
        let added = marker("1a")
        XCTAssertTrue(added.exists, "The added turn is not called 1a: \(markers.allElementsBoundByIndex.map(\.label))")
        // A point on the map is a few metres of track at this scale.
        XCTAssertEqual(
            metres(of: added).map { abs($0 - found) <= 15 }, true,
            "The turn was not added where clicked: \(added.label), turn 2 was at \(found)")

        try dragTurnOne(toward: added)

        // Add Turn adds one after the selected turn; a right-click removes it, and Undo restores it.
        app.buttons["turns.add"].click()
        expectTurns(4, "Add Turn added no turn")
        expectTheSheetFitsWithTwoTurnsAdded()
        let extra = try XCTUnwrap(
            markers.allElementsBoundByIndex.first { $0.isSelected },
            "The turn Add Turn added is not selected")
        let extraName = extra.identifier
        extra.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).rightClick()
        let remove = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'Remove Turn'"))
            .allElementsBoundByIndex.first { $0.isHittable }
        try XCTUnwrap(remove, "The added turn has no Remove Turn").click()
        expectTurns(3, "Remove Turn left the turn")
        menu("Edit", "Undo Remove Turn")
        expectTurns(4, "Undo Remove Turn did not bring it back")
        XCTAssertTrue(app.descendants(matching: .any)[extraName].exists, "Undo brought back another turn")
        menu("Edit", "Undo Add Turn")
        expectTurns(3, "Undo Add Turn left the turn")

        app.buttons["turns.done"].click()
        XCTAssertTrue(fields.firstMatch.waitForNonExistence(timeout: Self.timeout), "Done left the sheet up")

        // Kept for the circuit: the three turns, set by hand.
        openTheSheet()
        expectTurns(3, "Reopened, the sheet lost a turn")
        XCTAssertTrue(marker("1a").exists, "Reopened, the added turn is gone")
        XCTAssertTrue(setByHand.exists, "Reopened, the turns are not the circuit's")
        app.buttons["turns.cancel"].click()
        XCTAssertTrue(fields.firstMatch.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        // One step of the Logbook's Undo takes it all back.
        menu("Edit", "Undo Name Turns")
        openTheSheet()
        expectTurns(2, "Undo Name Turns left the added turn")
        XCTAssertFalse(setByHand.exists, "Undo Name Turns left the turns set")
        app.buttons["turns.cancel"].click()
    }
}
