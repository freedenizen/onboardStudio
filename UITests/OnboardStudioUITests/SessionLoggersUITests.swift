import XCTest

// ci-shard: 4
/// J104: a session of the Logbook is given its second logger's file, which is lined up with its own by what both
/// recorded, and read with it from then on (#936).
final class SessionLoggersUITests: OnboardStudioUITestCase {
    @MainActor
    func testASessionIsGivenItsSecondLoggersFile() throws {
        openSessionWithALogger(loggerFile: ".line-up/\(Self.ecuFile)", answer: nil)
        XCTAssertFalse(loggerLineUp.exists, "The file is with the session already")
        menu("Session", "Add Logger File…")
        expectLineUp(says: "Lined up by RPM")

        // By another channel, cleared, and back: each a step of Undo.
        lineUpWith("By Throttle")
        expectLineUp(says: "Lined up by Throttle")
        lineUpWith("Clear Line-Up")
        expectLineUp(says: "Not lined up, so nothing is read from it.")
        undoInLogbook("Clear Line-Up")
        expectLineUp(says: "Lined up by Throttle")
        undoInLogbook("Line Up \(Self.ecuFile)")
        expectLineUp(says: "Lined up by RPM")
        // Added and lined up in one step.
        undoInLogbook("Add \(Self.ecuFile) to Session")
        XCTAssertTrue(loggerLineUp.waitForNonExistence(timeout: Self.timeout), "Undo left the file with the session")
    }

    /// Kept with the session from a video, it is lined up there too, and the Session menu has its Line Up with….
    @MainActor
    func testAFileKeptFromAVideoIsLinedUp() throws {
        openSessionWithALogger(loggerFile: ".line-up/\(Self.ecuFile)", answer: "This Session")
        expectLineUp(says: "Lined up by RPM")
        let session = app.menuBars.menuBarItems["Session"]
        session.click()
        XCTAssertTrue(
            session.menus.menuItems["Line Up \(Self.ecuFile) with…"].waitForExistence(timeout: Self.timeout),
            "The Session menu does not line the file up")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testTheSessionsOwnFileIsRefused() throws {
        openSessionWithALogger(loggerFile: ".line-up/line-up-logger.csv", answer: nil)
        menu("Session", "Add Logger File…")
        let words = app.staticTexts.matching(
            NSPredicate(format: "value CONTAINS 'own file' OR label CONTAINS 'own file'")
        ).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: Self.timeout), "Not said why it was not added")
        app.windows.buttons["OK"].firstMatch.click()
        XCTAssertTrue(words.waitForNonExistence(timeout: Self.timeout), "The alert did not close")
    }
}
