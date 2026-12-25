import XCTest

// ci-shard: 3
/// J55: the Logbook from the menu bar and the keyboard (#450). With the Logbook in front, the
/// Session menu acts on the session whose detail is on show, ⌘1–⌘3 switch its views and ⌘F finds;
/// the editor's menus are dimmed and leave their keys to the Logbook.
final class LogbookMenuUITests: OnboardStudioUITestCase {
    private var rows: XCUIElementQuery {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes)
    }

    /// Something only a session's detail has.
    private var detail: XCUIElement { app.staticTexts["logbook.detail.laps"] }

    /// Waits until the table lists `count` sessions.
    @MainActor
    private func expectRows(_ count: Int, _ message: String) {
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "\(message): \(rows.count)")
    }

    /// The Logbook at launch, the fixture day added and its first session selected.
    @MainActor
    private func selectASession() {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No sessions listed")
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(detail.waitForExistence(timeout: Self.timeout), "No detail for the selected session")
    }

    /// `item` of the menu bar's `menu`, with the menu left open; Escape closes it.
    @MainActor
    private func menuItem(_ menu: String, _ item: String) -> XCUIElement {
        let bar = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(bar.waitForExistence(timeout: Self.timeout), "No \(menu) menu")
        bar.click()
        let entry = bar.menus.menuItems[item]
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No \(menu) ▸ \(item)")
        return entry
    }

    @MainActor
    func testTheSessionMenuActsOnTheSelectedSession() throws {
        selectASession()

        // A menu of its own, between View and Project.
        let titles = app.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        let session = try XCTUnwrap(titles.firstIndex(of: "Session"), "No Session menu: \(titles)")
        let view = try XCTUnwrap(titles.firstIndex(of: "View"))
        let project = try XCTUnwrap(titles.firstIndex(of: "Video"))
        XCTAssertTrue(view < session && session < project, "Session is not between View and Video: \(titles)")
        XCTAssertTrue(menuItem("Session", "New Video from Session").isEnabled)
        app.typeKey(.escape, modifierFlags: [])

        // With no project in front, the project's commands are dimmed; the attribute window, which
        // works without a project, is not.
        XCTAssertFalse(menuItem("Video", "Add Clip…").isEnabled, "Add Clip… is live with no project")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(menuItem("Video", "Map Attributes…").isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(menuItem("Playback", "Play").isEnabled, "Play is live with no project")
        app.typeKey(.escape, modifierFlags: [])

        // Session ▸ Coach… opens Coaching on the session, as the detail's button does.
        menu("Session", "Coach…")
        let coaching = app.windows["Coaching"]
        XCTAssertTrue(coaching.waitForExistence(timeout: Self.timeout * 2), "Coach… did not open Coaching")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(coaching.waitForNonExistence(timeout: Self.timeout))

        // ⌃⌘C from the Logbook does the same: Video ▸ Coaching…, dimmed, does not take the key.
        menu("Window", "Logbook")
        XCTAssertTrue(detail.waitForExistence(timeout: Self.timeout))
        app.typeKey("c", modifierFlags: [.command, .control])
        XCTAssertTrue(coaching.waitForExistence(timeout: Self.timeout * 2), "⌃⌘C did not reach Coach…")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(coaching.waitForNonExistence(timeout: Self.timeout))

        // Session ▸ Remove from Logbook takes the session out with no question, and Edit ▸ Undo,
        // named for it, brings it back (#454).
        menu("Window", "Logbook")
        let count = rows.count
        menu("Session", "Remove from Logbook")
        expectRows(count - 1, "Remove from Logbook removed nothing")
        menu("Edit", "Undo Remove Session")
        expectRows(count, "Undo did not bring the session back")
    }

    /// ⌥⌘A with a session chosen is Session ▸ Map Attributes… (#932): Video's item of the same name lets
    /// the key go, and stays there to be chosen.
    @MainActor
    func testMapAttributesBelongsToTheSessionInTheLogbook() throws {
        selectASession()
        XCTAssertTrue(menuItem("Session", "Map Attributes…").isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(menuItem("Video", "Map Attributes…").isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        // The day has no car, so the session's own level is what there is to map.
        expect(app.staticTexts["attributes.explanation"], toContain: "This session only")
    }

    @MainActor
    func testTheKeysSwitchViewsFindAndRemove() throws {
        selectASession()
        let count = rows.count

        // ⌘2 shows Trends and ⌘3 the Season in place of the sessions, with the session chosen still
        // beside them (#503); ⌘1 brings the sessions back.
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(table.waitForNonExistence(timeout: Self.timeout), "⌘2 did not leave the sessions")
        XCTAssertTrue(detail.exists, "The session went when Trends came")
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(
            app.descendants(matching: .any)["logbook.season"].waitForExistence(timeout: Self.timeout),
            "⌘3 did not show the Season")
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout), "⌘1 did not bring the sessions back")
        XCTAssertTrue(detail.exists)

        // ⌘F puts the keyboard in the search field.
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields.firstMatch
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate { element, _ in
                ((element as? XCUIElement)?.value(forKey: "hasKeyboardFocus") as? Bool) == true
            }, object: search)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: Self.timeout), .completed, "⌘F did not find")
        app.typeText("zzzz")
        XCTAssertTrue(detail.waitForNonExistence(timeout: Self.timeout), "The search did not narrow")

        // ⌘⌫ in the search field deletes the text, as in any text field, and removes nothing.
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(detail.waitForExistence(timeout: Self.timeout), "⌘⌫ did not clear the search")
        expectRows(count, "⌘⌫ in the search field removed a session")

        // With the sessions in hand, ⌘⌫ removes the selected one, and ⌘Z brings it back (#454).
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        app.typeKey(.delete, modifierFlags: .command)
        expectRows(count - 1, "⌘⌫ did not remove the session")
        app.typeKey("z", modifierFlags: .command)
        expectRows(count, "⌘Z did not bring it back")
    }

    /// The Logbook is one of the Window menu's open windows, by its name, with a project in front
    /// of it (#758); choosing it there brings it back. It was listed only as the command ⌃⌘L.
    @MainActor
    func testTheLogbookIsListedInTheWindowMenu() throws {
        launch(logbook: true)
        let logbook = app.windows["Logbook"]
        XCTAssertTrue(logbook.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(projectWindows.firstMatch.waitForExistence(timeout: Self.timeout), "No new project")

        let bar = app.menuBars.menuBarItems["Window"]
        bar.click()
        // The command that opens it, and the window listed at the menu's foot.
        let named = NSPredicate(format: "title == 'Logbook' OR label == 'Logbook'")
        let items = bar.menus.menuItems.matching(named)
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: items)
        let titles = bar.menus.menuItems.allElementsBoundByIndex.map { $0.title.isEmpty ? $0.label : $0.title }
        XCTAssertEqual(
            XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed,
            "The Logbook is not among the open windows: \(titles)")
        items.element(boundBy: 1).click()
        let inFront = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.app.windows.firstMatch.title == "Logbook" },
            object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [inFront], timeout: Self.timeout), .completed, "Choosing it did not bring it forward")
    }
}
