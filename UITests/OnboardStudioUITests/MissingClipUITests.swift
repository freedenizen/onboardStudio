import XCTest

// ci-shard: 3
/// J77, J57 and J48: a session's clip that has the lap, its file not where it was (#1016). Analysis and Coaching said that no
/// clip covered it; they say what is the matter, and both have its picture once the file is back.
final class MissingClipUITests: OnboardStudioUITestCase {
    private var cannotOpen: XCUIElement { app.staticTexts["coaching.walkthrough.cannotOpen"] }

    @MainActor
    func testAClipWhoseFileIsGoneIsSaidToBeMissing() throws {
        launchWithASession()
        testing("More Fixtures", "Add Missing Clip Over the Best Lap")
        let clip = app.descendants(matching: .any).matching(identifier: "logbook.clip.gone.mp4").firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")

        let analysis = openAnalysis()
        let said = analysis.staticTexts.matching(identifier: "analysis.picture.missing")
        XCTAssertTrue(said.firstMatch.waitForExistence(timeout: Self.timeout * 2), "Nothing says there is no picture")
        let gone = said.matching(NSPredicate(format: "value CONTAINS 'its clip could not be found where it was'"))
        XCTAssertTrue(
            gone.firstMatch.exists, "The best lap's clip is not said to be missing: \(text(of: said.firstMatch))")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(analysis.waitForNonExistence(timeout: Self.timeout), "Analysis did not close")

        // The slow lap's corner has no clip; the same corner on the best lap has the one that is gone.
        walkToACornerOfTheBestLap()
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

    /// A file in the middle of the recording is missing (#1086). Both showed the picture of the file after it; they say
    /// which file cannot be found, and Coaching has the corner once it is back.
    @MainActor
    func testACornerInAMissingFileOfARecordingNamesTheFile() throws {
        launchWithASession()
        testing("More Fixtures", "Add Clip Over the Best Lap With a File Missing")
        let clip = app.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")

        let analysis = openAnalysis()
        // The player itself is not in the tree, only its controls and what is under it.
        let play = analysis.buttons["analysis.picture.play"]
        XCTAssertTrue(play.waitForExistence(timeout: Self.timeout * 2), "No picture of the best lap")
        let inPlaceOfIt = analysis.staticTexts["analysis.picture.missingFile"]
        XCTAssertFalse(inPlaceOfIt.exists, "The lap's start is in the first file, which is there")
        let corners = analysis.menuButtons["analysis.corners"]
        corners.click()
        let corner = corners.menuItems.firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: Self.timeout), "No corners")
        corner.click()
        XCTAssertTrue(
            inPlaceOfIt.waitForExistence(timeout: Self.timeout), "Another file's picture is shown for the corner")
        expect(inPlaceOfIt, toContain: "file gone.mp4 could not be found where it was")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(analysis.waitForNonExistence(timeout: Self.timeout), "Analysis did not close")

        walkToACornerOfTheBestLap()
        XCTAssertTrue(cannotOpen.isThere(within: Self.timeout), "Watch does not say that the file is missing")
        expect(cannotOpen, toContain: "file gone.mp4 could not be found where it was")
        // The approach begins 0.7 s before the first file ends, and that much of the corner is there to watch.
        let watch = app.buttons["coaching.walkthrough.watch"]
        XCTAssertTrue(watch.exists, "Watch does not offer what there is of the corner")
        testing("More Fixtures", "Put the Missing Clip Back")
        app.buttons["coaching.walkthrough.openAgain"].click()
        XCTAssertTrue(cannotOpen.waitForNonExistence(timeout: Self.timeout), "Try Again did not find the file")
        XCTAssertTrue(watch.isThere(within: Self.timeout), "Nothing to watch once the file is back")
        XCTAssertFalse(cannotOpen.exists, "The file is still said to be missing")
    }

    /// New Video from a session whose recording has a file missing (#1089): the files after it are in the same clip of
    /// the video, and the status line still names the missing one once the circuit is recognised.
    @MainActor
    func testANewVideoNamesTheFileItWasMadeWithout() throws {
        launchWithASession()
        testing("More Fixtures", "Add Clip Over the Best Lap With a File Missing")
        let clip = app.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The session does not list its clip")

        XCTAssertTrue(sessionNewProject.isReady(within: Self.timeout), "No New Video on the session")
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.isThere(within: Self.timeout), "No new video")
        let input = sidebarInput("test-3s")
        XCTAssertTrue(input.isReady(within: Self.timeout * 2), "The clip is not in the video")
        // What the video says last of the files it was given: the circuit, in place of the line-up, which it says first.
        expectStatus(containing: "Recognised Thunderhill", settled: true)
        expectStatus(containing: "Left out gone.mp4, which is not where the Logbook has it", settled: true)
        input.click()
        let files = app.descendants(matching: .any).matching(identifier: "chapter.test-3s.mp4")
        let both = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count >= 2"), object: files)
        XCTAssertEqual(
            XCTWaiter().wait(for: [both], timeout: Self.timeout), .completed,
            "The file after the missing one is not in the clip: \(files.count)")
    }

    /// The Logbook with one session at a circuit, selected.
    @MainActor
    private func launchWithASession() {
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
    }

    /// Analyse Laps… on the session.
    @MainActor
    private func openAnalysis() -> XCUIElement {
        toolbarMenu("logbook.more", "Analyse Laps…")
        let analysis = app.windows["Analysis"]
        XCTAssertTrue(analysis.isThere(within: Self.timeout), "No Analysis window")
        return analysis
    }

    /// Coach… on the session, at the first corner of its best lap, which is the one its clip covers.
    @MainActor
    private func walkToACornerOfTheBestLap() {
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
    }
}
