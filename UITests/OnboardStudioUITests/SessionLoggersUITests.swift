import XCTest

// ci-shard: 4
/// J104: a session of the Logbook is given its second logger's file, which is lined up with its own by what both
/// recorded, and read with it from then on (#936).
final class SessionLoggersUITests: OnboardStudioUITestCase {
    private static let ecu = "line-up-ecu.csv"

    /// The Logbook with the pair's GPS logger as its one session, chosen; the ECU's file kept with it as
    /// `answer` says in the video's question, or left out of both.
    @MainActor
    private func openSession(loggerFile: String, answer: String?) {
        launch(environment: ["ONBOARD_TEST_LOGGER_FILE": loggerFile])
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        if let answer {
            answerWhoseFile(Self.ecu, with: answer)
            expectStatus(containing: "as another logger of that session")
        } else {
            let question = whoseFileAnswer(Self.ecu)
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

    private var lineUp: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.otherLogger.lineUp.\(Self.ecu)").firstMatch
    }

    @MainActor
    private func expectLineUp(says words: String) {
        XCTAssertTrue(lineUp.waitForExistence(timeout: Self.timeout), "The session does not list the file")
        let says = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words), object: lineUp)
        XCTAssertEqual(
            XCTWaiter().wait(for: [says], timeout: Self.timeout), .completed, "Not “\(words)”: \(lineUp.label)")
    }

    /// Chooses from the row's **Line Up with…**, whose channels are there once both files have been read.
    @MainActor
    private func lineUpWith(_ item: String) {
        let button = app.menuButtons["logbook.otherLogger.lineUpWith.\(Self.ecu)"]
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
    private func undo(_ name: String) {
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        let item = edit.menus.menuItems["Undo \(name)"]
        XCTAssertTrue(item.isReady(within: Self.timeout), "\(name) is not a step of the Logbook's Undo")
        item.click()
    }

    @MainActor
    func testASessionIsGivenItsSecondLoggersFile() throws {
        openSession(loggerFile: ".line-up/\(Self.ecu)", answer: nil)
        XCTAssertFalse(lineUp.exists, "The file is with the session already")
        menu("Session", "Add Logger File…")
        expectLineUp(says: "Lined up by RPM")

        // By another channel, cleared, and back: each a step of Undo.
        lineUpWith("By Throttle")
        expectLineUp(says: "Lined up by Throttle")
        lineUpWith("Clear Line-Up")
        expectLineUp(says: "Not lined up, so nothing is read from it.")
        undo("Clear Line-Up")
        expectLineUp(says: "Lined up by Throttle")
        undo("Line Up \(Self.ecu)")
        expectLineUp(says: "Lined up by RPM")
        // Added and lined up in one step.
        undo("Add \(Self.ecu) to Session")
        XCTAssertTrue(lineUp.waitForNonExistence(timeout: Self.timeout), "Undo left the file with the session")
    }

    /// Kept with the session from a video, it is lined up there too, and the Session menu has its Line Up with….
    @MainActor
    func testAFileKeptFromAVideoIsLinedUp() throws {
        openSession(loggerFile: ".line-up/\(Self.ecu)", answer: "This Session")
        expectLineUp(says: "Lined up by RPM")
        let session = app.menuBars.menuBarItems["Session"]
        session.click()
        XCTAssertTrue(
            session.menus.menuItems["Line Up \(Self.ecu) with…"].waitForExistence(timeout: Self.timeout),
            "The Session menu does not line the file up")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testTheSessionsOwnFileIsRefused() throws {
        openSession(loggerFile: ".line-up/line-up-logger.csv", answer: nil)
        menu("Session", "Add Logger File…")
        let words = app.staticTexts.matching(
            NSPredicate(format: "value CONTAINS 'own file' OR label CONTAINS 'own file'")
        ).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: Self.timeout), "Not said why it was not added")
        app.windows.buttons["OK"].firstMatch.click()
        XCTAssertTrue(words.waitForNonExistence(timeout: Self.timeout), "The alert did not close")
    }
}
