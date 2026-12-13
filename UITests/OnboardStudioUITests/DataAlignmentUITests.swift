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
}
