import XCTest

/// A session of the Logbook and its second logger's file, for the tests of how the two are lined up (#936).
extension OnboardStudioUITestCase {
    /// The ECU's file of the invented pair, whose second 0 is the session's second 17.5.
    static let ecuFile = "line-up-ecu.csv"

    /// The Logbook with the pair's GPS logger as its one session, chosen; the ECU's file kept with it as
    /// `answer` says in the video's question, or left out of both.
    @MainActor
    func openSessionWithALogger(loggerFile: String, answer: String?) {
        launch(environment: ["ONBOARD_TEST_LOGGER_FILE": loggerFile])
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        if let answer {
            answerWhoseFile(Self.ecuFile, with: answer)
            expectStatus(containing: "as another logger of that session")
        } else {
            let question = whoseFileAnswer(Self.ecuFile)
            XCTAssertTrue(question.waitForExistence(timeout: Self.timeout), "Not asked whose the second file is")
            app.buttons["whoseFile.cancel"].click()
            XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "Cancel did not close the sheet")
        }
        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.isThere(within: Self.timeout), "The logbook is empty")
        let rows = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No session")
        // A Logbook row is not hittable as an element: a click just inside it, as the other Logbook tests do.
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
    }

    @MainActor
    var loggerLineUp: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.otherLogger.lineUp.\(Self.ecuFile)").firstMatch
    }

    @MainActor
    func expectLineUp(says words: String) {
        XCTAssertTrue(loggerLineUp.waitForExistence(timeout: Self.timeout), "The session does not list the file")
        let says = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words), object: loggerLineUp
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [says], timeout: Self.timeout), .completed, "Not “\(words)”: \(loggerLineUp.label)")
    }

    /// Chooses from the row's **Line Up with…**, whose channels are there once both files have been read.
    @MainActor
    func lineUpWith(_ item: String) {
        let button = app.menuButtons["logbook.otherLogger.lineUpWith.\(Self.ecuFile)"]
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No Line Up with…")
        reveal(button)
        let choice = button.menuItems[item]
        repeatUntil(
            choice, matches: NSPredicate(format: "hittable == true"), attempts: 5, each: 3, "\(item) is not offered"
        ) {
            if button.menuItems.firstMatch.exists { app.typeKey(.escape, modifierFlags: []) }
            button.click()
        }
        choice.click()
    }

    /// Clicks **Undo *name*** in the Edit menu.
    @MainActor
    func undoInLogbook(_ name: String) {
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        let item = edit.menus.menuItems["Undo \(name)"]
        XCTAssertTrue(item.isReady(within: Self.timeout), "\(name) is not a step of the Logbook's Undo")
        item.click()
    }
}

/// The keyboard in a field of the Logbook, and what Edit ▸ Undo makes of what is typed there (#1055).
extension OnboardStudioUITestCase {
    /// Clicks `field` and types `words` over all it holds; the edit is not ended.
    @MainActor
    func typeOver(
        _ field: XCUIElement, _ words: String, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        field.click()
        expectKeyboardFocus(in: field, what, file: file, line: line)
        field.typeKey("a", modifierFlags: .command)
        field.typeText(words)
        expect(field, toRead: words, settled: true, file: file, line: line)
    }

    /// The Edit menu's Undo and Redo by name; "Undo" and "Redo" alone are what they read with nothing to take back.
    @MainActor
    func expectEditMenu(
        undo: String, redo: String, _ when: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let titles = undoRedoTitles()
        XCTAssertEqual(titles.undo, undo, when, file: file, line: line)
        XCTAssertEqual(titles.redo, redo, when, file: file, line: line)
    }

    /// Return in `field`, which has had the keyboard since it was typed in, makes a step of its own over the one named
    /// `step`, made elsewhere meanwhile.
    @MainActor
    func expectReturnToWrite(
        in field: XCUIElement, _ what: String, over step: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        // Were the keyboard gone, leaving the field would have written it and Return would show nothing (#1058).
        expectKeyboardFocus(in: field, what, file: file, line: line)
        app.typeKey(.return, modifierFlags: [])
        let written = undoRedoTitles().undo
        XCTAssertFalse(
            [step, "Undo Typing", "Undo"].contains(written), "\(what) wrote nothing with Return: \(written)",
            file: file, line: line)
    }

    @MainActor
    func expect(
        _ checkbox: XCUIElement, isOn: Bool, _ when: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let expected = NSPredicate { _, _ in "\(checkbox.value ?? "")" == (isOn ? "1" : "0") }
        let read = XCTNSPredicateExpectation(predicate: expected, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [read], timeout: Self.timeout), .completed,
            "\(when), the checkbox reads \(checkbox.value ?? "nothing")", file: file, line: line)
    }
}
