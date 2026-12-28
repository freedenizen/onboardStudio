import XCTest

// ci-shard: 3
/// J66: name a circuit's turns from its card in the Logbook (#550), or from Session ▸ Name Turns…
/// (#819). The sheet draws the circuit from the best lap there with a field for each corner; a name
/// typed there is kept for the circuit, the card says so, and Edit ▸ Undo Name Turns takes it back.
final class TurnNamingUITests: OnboardStudioUITestCase {
    private var sidebar: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
    }

    private func field(_ number: Int) -> XCUIElement { app.textFields["turns.name.\(number)"] }

    /// The card's line about the circuit's turns (#819).
    private var turnsLine: XCUIElement { app.descendants(matching: .any)["circuit.card.turns"] }

    /// What the card's line says, or `nil` with no line.
    private var turnsLineWords: String? { turnsLine.exists ? turnsLine.label : nil }

    /// Waits until the card's line reads as `matches` says.
    @MainActor
    private func expectTurnsLine(
        _ what: String, file: StaticString = #filePath, line: UInt = #line, _ matches: @escaping (String?) -> Bool
    ) {
        let wait = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in matches(self.turnsLineWords) }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [wait], timeout: Self.timeout), .completed,
            "\(what): the card reads “\(turnsLineWords ?? "nothing")”", file: file, line: line)
    }

    /// Session ▸ Name Turns…, left open; Escape closes it.
    @MainActor
    private func nameTurnsItem() -> XCUIElement {
        let bar = app.menuBars.menuBarItems["Session"]
        XCTAssertTrue(bar.isReady(within: Self.timeout), "No Session menu")
        bar.click()
        let item = bar.menus.menuItems["Name Turns…"]
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "No Session ▸ Name Turns…")
        return item
    }

    /// The fixture session entered in the Logbook, with nothing chosen yet.
    @MainActor
    private func enterTheFixtureSession() {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
    }

    /// Opens the sheet from the card and waits for the lap to be read.
    @MainActor
    private func openTheSheet() {
        app.buttons["circuit.card.nameTurns"].click()
        XCTAssertTrue(field(1).waitForExistence(timeout: Self.timeout * 2), "The sheet has no field for corner 1")
        XCTAssertTrue(app.descendants(matching: .any)["turns.map"].exists, "The sheet draws no map")
    }

    @MainActor
    func testATurnNamedOnTheCardIsKeptForTheCircuitUntilUndone() throws {
        enterTheFixtureSession()
        // The synthetic laps placed at the catalogue's Thunderhill: two corners, counted 1 and 2.
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.isReady(within: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        XCTAssertTrue(app.buttons["circuit.card.nameTurns"].waitForExistence(timeout: Self.timeout), "No card")
        // Before any name is kept, the card counts the two corners and names none (#819).
        let before = turnsLineWords
        XCTAssertNotEqual(before.map { $0.contains("all named") }, true, "Unnamed turns read as named: \(before ?? "")")

        openTheSheet()
        expect(field(1), toRead: "1")
        expect(field(2), toRead: "2", settled: true)
        field(2).click()
        field(2).typeKey("a", modifierFlags: .command)
        field(2).typeText("3a")
        app.buttons["turns.done"].click()
        XCTAssertTrue(field(1).waitForNonExistence(timeout: Self.timeout), "Done left the sheet up")
        // The card says what was kept, as soon as the sheet is done with (#819): one turn named,
        // the other kept with its number, which is not a name (#870).
        expectTurnsLine("Done did not change the card's line") { words in
            words != before && words?.contains("1 named") == true && words?.contains("all named") == false
        }

        openTheSheet()
        expect(field(2), toRead: "3a", settled: true)
        app.buttons["turns.cancel"].click()
        XCTAssertTrue(field(1).waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        menu("Edit", "Undo Name Turns")
        expectTurnsLine("Undo Name Turns did not put the card's line back") { $0 == before }
        openTheSheet()
        expect(field(2), toRead: "2", settled: true)
        app.buttons["turns.cancel"].click()
    }

    /// #819: Session ▸ Name Turns… opens the same sheet as the card's button, for the circuit on
    /// show, and is dimmed while no circuit or session is.
    @MainActor
    func testNameTurnsIsInTheSessionMenu() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        // An empty logbook: no circuit is on show, and no lap to name turns on.
        XCTAssertFalse(nameTurnsItem().isEnabled, "Name Turns… is live with no circuit on show")
        app.typeKey(.escape, modifierFlags: [])

        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.isReady(within: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        XCTAssertTrue(app.buttons["circuit.card.nameTurns"].waitForExistence(timeout: Self.timeout), "No card")
        let item = nameTurnsItem()
        XCTAssertTrue(item.isEnabled, "Name Turns… is dimmed with the circuit's card showing")
        item.click()
        XCTAssertTrue(field(1).waitForExistence(timeout: Self.timeout * 2), "The menu item opened no sheet")
        XCTAssertTrue(app.descendants(matching: .any)["turns.map"].exists, "The sheet draws no map")
        expect(field(1), toRead: "1")
        expect(field(2), toRead: "2", settled: true)
        app.buttons["turns.cancel"].click()
        XCTAssertTrue(field(1).waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")
    }
}
