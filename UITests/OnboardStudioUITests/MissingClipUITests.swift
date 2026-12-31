import XCTest

// ci-shard: 3
/// J77 and J57: a session's clip that has the lap, its file not where it was (#1016). Analysis and Coaching said that no
/// clip covered it; they say what is the matter, and both have its picture once the file is back.
final class MissingClipUITests: OnboardStudioUITestCase {
    private var cannotOpen: XCUIElement { app.staticTexts["coaching.walkthrough.cannotOpen"] }

    @MainActor
    func testAClipWhoseFileIsGoneIsSaidToBeMissing() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        testing("More Fixtures", "Add Missing Clip Over the Best Lap")
        let clip = app.descendants(matching: .any).matching(identifier: "logbook.clip.gone.mp4").firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")

        toolbarMenu("logbook.more", "Analyse Laps…")
        let analysis = app.windows["Analysis"]
        XCTAssertTrue(analysis.isThere(within: Self.timeout), "No Analysis window")
        let said = analysis.staticTexts.matching(identifier: "analysis.picture.missing")
        XCTAssertTrue(said.firstMatch.waitForExistence(timeout: Self.timeout * 2), "Nothing says there is no picture")
        let gone = said.matching(NSPredicate(format: "value CONTAINS 'its clip could not be found where it was'"))
        XCTAssertTrue(
            gone.firstMatch.exists, "The best lap's clip is not said to be missing: \(text(of: said.firstMatch))")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(analysis.waitForNonExistence(timeout: Self.timeout), "Analysis did not close")

        // The slow lap's corner has no clip; the same corner on the best lap has the one that is gone.
        app.buttons["logbook.coach"].click()
        let step = app.staticTexts["coaching.walkthrough.step"]
        XCTAssertTrue(step.isThere(within: Self.timeout * 2), "No walkthrough")
        app.buttons["coaching.walkthrough.change"].click()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout), "No lap to choose under Change…")
        choosePopUpItem("Lap 3 — 0:44.60", in: lapPicker)
        app.typeKey(.escape, modifierFlags: [])
        expect(app.staticTexts["coaching.walkthrough.headline"], toContain: "Lap 3", settled: true)
        app.buttons["coaching.walkthrough.next"].click()
        XCTAssertTrue(cannotOpen.isThere(within: Self.timeout), "Watch does not say that the clip is missing")
        expect(cannotOpen, toContain: "could not be found where it was")
        XCTAssertFalse(app.staticTexts["coaching.walkthrough.noVideo"].exists, "Watch says no clip covers the corner")

        // The same clip's file back where it was, Try Again finds it.
        testing("More Fixtures", "Put the Missing Clip Back")
        app.buttons["coaching.walkthrough.openAgain"].click()
        XCTAssertTrue(
            app.buttons["coaching.walkthrough.watch"].isThere(within: Self.timeout), "Try Again did not find the clip")
        XCTAssertFalse(cannotOpen.exists)

        // So does Analyse Laps… on the session the window had, which had it missing.
        menu("Window", "Logbook")
        toolbarMenu("logbook.more", "Analyse Laps…")
        XCTAssertTrue(analysis.isThere(within: Self.timeout), "No Analysis window")
        XCTAssertTrue(gone.firstMatch.waitForNonExistence(timeout: Self.timeout * 2), "Analysis did not look again")
    }
}
