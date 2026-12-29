import XCTest

// ci-shard: 2
/// J80: line a second logger up with the first by what both recorded (#562).
final class DataAlignmentUITests: OnboardStudioUITestCase {
    @MainActor
    func testASecondDataFileIsLinedUpByItsRPM() throws {
        launch()
        // A GPS logger and an ECU log long enough to line up; the two-second RaceChrono pair the
        // test used to add now shares no channel that could place it (#842).
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        // The project has data when the ECU log comes, so it asks whose that file is (#841): a
        // second logger of this session.
        answerWhoseFile("line-up-ecu.csv", with: "This Session")
        let second = sidebarInput("line-up-ecu")
        XCTAssertTrue(second.isReady(within: Self.timeout), "Second file not listed")
        second.click()
        // It lies as the Logbook has the two lined up (J106), until this video is to say so itself.
        choosePopUpItem("This Video’s Own", in: app.popUpButtons["sync.loggerSource"])
        // Somewhere else, so that lining it up is something to undo.
        let start = app.textFields["sync.startPosition"]
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout), "It cannot be placed here")
        reveal(start)
        start.click()
        expectKeyboardFocus(in: start, "The start position")
        app.typeKey("a", modifierFlags: .command)
        app.typeText("5\r")
        // Leave the field, which keeps the keyboard after Return: Undo would be about what it shows (#1052).
        sidebarInput("line-up-logger").click()
        second.click()

        let lineUp = app.menuButtons["sync.lineUp"]
        XCTAssertTrue(lineUp.waitForExistence(timeout: Self.timeout), "No Line Up with… for the second file")
        reveal(lineUp)
        lineUp.click()
        let byRPM = lineUp.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'By RPM'")).firstMatch
        XCTAssertTrue(byRPM.isReady(within: Self.timeout), "RPM is not offered")
        byRPM.click()
        expectStatus(containing: "Lined up by RPM: line-up-ecu begins 17.50 s after line-up-logger", settled: true)
        // With the menu open, and given a moment: read at once from a closed menu, the item was
        // still plain Undo on a slow runner (#512).
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        XCTAssertTrue(
            edit.menus.menuItems["Undo Line Up Data File"].waitForExistence(timeout: Self.timeout),
            "Not a step of Undo: it reads “\(edit.menus.firstMatch.menuItems.firstMatch.title)”")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// #865: the same menu in the file's own right-click menu, beside Remove, and in the Session
    /// menu for the data file selected — where the new-user review looked first. Each channel is
    /// named as the rest of the app names it; for the project's first file the item is dimmed.
    @MainActor
    func testLineUpWithIsInTheFilesMenuAndTheSessionMenu() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        // Of a session of its own: another logger's of this one is lined up in the Logbook (J106).
        answerWhoseFile("line-up-ecu.csv", with: "New Session")
        let second = sidebarInput("line-up-ecu")
        XCTAssertTrue(second.isReady(within: Self.timeout), "Second file not listed")
        second.click()
        // Both files read: the inspector offers its menu.
        XCTAssertTrue(app.menuButtons["sync.lineUp"].waitForExistence(timeout: Self.timeout), "Files not read")
        let title = "Line Up with line-up-logger"

        // The file's own menu. Its items are in the tree before the submenu opens: hover until the
        // one wanted can be clicked, as `menu(_:_:_:)` does for the menu bar.
        second.rightClick()
        let inFileMenu = app.menuItems.matching(NSPredicate(format: "title == %@", title))
            .allElementsBoundByIndex.first(where: \.isHittable)
        let lineUp = try XCTUnwrap(inFileMenu, "No Line Up with on the file's menu")
        XCTAssertTrue(
            app.menuItems.matching(NSPredicate(format: "title == 'Remove'")).allElementsBoundByIndex
                .contains(where: \.isHittable), "Remove is not beside it")
        let byRPM = lineUp.menuItems["By RPM"]
        var tries = 0
        repeatUntil(
            byRPM, matches: NSPredicate(format: "hittable == true"), attempts: 4, each: 2, "\(title) did not open"
        ) {
            if tries.isMultiple(of: 2) { lineUp.hover() } else { lineUp.click() }
            tries += 1
        }
        byRPM.click()
        expectStatus(containing: "by RPM")

        // The Session menu, for the data file selected.
        menu("Session", title, "By Throttle")
        expectStatus(containing: "by Throttle", settled: true)

        // The first file is what the others are lined up with: there, dimmed.
        sidebarInput("line-up-logger").click()
        let session = app.menuBars.menuBarItems["Session"]
        session.click()
        let dimmed = session.menus.menuItems["Line Up with First Data File"]
        XCTAssertTrue(dimmed.waitForExistence(timeout: Self.timeout), "No dimmed Line Up with for the first file")
        XCTAssertFalse(dimmed.isEnabled, "Line Up with is offered for the first file")
        app.typeKey(.escape, modifierFlags: [])
    }
}
