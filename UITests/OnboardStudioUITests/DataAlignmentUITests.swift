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
        XCTAssertTrue(sidebarInput("line-up-logger").waitForExistence(timeout: Self.timeout), "First file not listed")
        // The project has data when the ECU log comes, so it asks whose that file is (#841): a
        // second logger of this session.
        answerWhoseFile("line-up-ecu.csv", with: "This Session")
        let second = sidebarInput("line-up-ecu")
        XCTAssertTrue(second.waitForExistence(timeout: Self.timeout), "Second file not listed")
        second.click()

        let lineUp = app.menuButtons["sync.lineUp"]
        XCTAssertTrue(lineUp.waitForExistence(timeout: Self.timeout), "No Line Up with… for the second file")
        reveal(lineUp)
        lineUp.click()
        let byRPM = lineUp.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'By RPM'")).firstMatch
        XCTAssertTrue(byRPM.waitForExistence(timeout: Self.timeout), "RPM is not offered")
        byRPM.click()
        expectStatus(containing: "Lined up by RPM: line-up-ecu begins 17.50 s after line-up-logger")
        // With the menu open, and given a moment: read at once from a closed menu, the item was
        // still plain Undo on a slow runner (#512).
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        XCTAssertTrue(
            edit.menus.menuItems["Undo Line Up Data File"].waitForExistence(timeout: Self.timeout),
            "Not a step of Undo")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// #865: the same menu in the file's own right-click menu, beside Remove, and in the Session
    /// menu for the data file selected — where the new-user review looked first. Each channel is
    /// named as the rest of the app names it; for the project's first file the item is dimmed.
    @MainActor
    func testLineUpWithIsInTheFilesMenuAndTheSessionMenu() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").waitForExistence(timeout: Self.timeout), "First file not listed")
        answerWhoseFile("line-up-ecu.csv", with: "This Session")
        let second = sidebarInput("line-up-ecu")
        XCTAssertTrue(second.waitForExistence(timeout: Self.timeout), "Second file not listed")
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
        expectStatus(containing: "by Throttle")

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
