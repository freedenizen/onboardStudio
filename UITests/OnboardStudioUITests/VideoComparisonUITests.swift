import XCTest

// ci-shard: 4
/// J109: a video has its own lap to compare with, set beside what draws it and with the exports of one lap (#937).
final class VideoComparisonUITests: OnboardStudioUITestCase {
    private var comparedWith: XCUIElement { app.popUpButtons["comparison.reference"] }

    /// The fixture's clip is three seconds long: of its laps only the first begins in the video.
    @MainActor
    private func openTheLaps() {
        launch()
        addFixtureVideo()
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").isThere(within: Self.timeout), "No fixture data")
    }

    /// Beside the callout, the lap is chosen as in Coaching and is one step of Undo; a map shows it once it draws it.
    @MainActor
    func testTheComparisonIsSetBesideWhatDrawsIt() throws {
        openTheLaps()
        toolbarMenu("toolbar.addObject", "Corner Callout")
        XCTAssertTrue(comparedWith.isThere(within: Self.timeout), "Nothing to compare with beside the callout")
        expect(comparedWith, isNamedOnce: "Compared with")
        let best = comparedWith.value as? String ?? ""
        choosePopUpItem("Fastest rolling lap", in: comparedWith)
        expect(comparedWith, toRead: "Fastest rolling lap", settled: true)

        // The whole video's: a map asks for it once it draws a lap against another, and has the same.
        toolbarMenu("toolbar.addObject", "Track Map")
        let delta = app.switches["trackMap.colorByDelta"]
        XCTAssertTrue(delta.isThere(within: Self.timeout), "No map")
        XCTAssertFalse(comparedWith.exists, "A map that compares nothing asks what to compare with")
        reveal(delta)
        delta.click()
        XCTAssertTrue(comparedWith.waitForExistence(timeout: Self.timeout), "Nothing to compare with beside the map")
        expect(comparedWith, toRead: "Fastest rolling lap", settled: true)

        menu("Edit", "Undo Change Delta Colouring")
        menu("Edit", "Undo Add Track Map")
        menu("Edit", "Undo Change Comparison")
        sidebarObject("Corner Callout").click()
        expect(comparedWith, toRead: best, settled: true)
    }

    /// The corner clips are of the lap chosen with them, and are read again when it changes.
    @MainActor
    func testTheCornerClipsAreOfTheLapChosen() throws {
        openTheLaps()
        app.buttons["toolbar.export"].click()
        choose("Every corner, one file each", inPopUpShowing: "Whole video")
        let files = app.staticTexts["export.cornerFiles"]
        expect(files, toContain: "Turn 1")
        let lap = app.popUpButtons["comparison.lap"]
        XCTAssertTrue(lap.waitForExistence(timeout: Self.timeout), "No lap to choose")
        expect(lap, isNamedOnce: "Lap")
        choosePopUpItem("Lap 4", in: lap)
        expect(files, toContain: "outside this video", settled: true)
        // Read again for the second choice as for the first.
        choosePopUpItem("Lap 1", in: lap)
        expect(files, toContain: "Turn 1", settled: true)
        // It lost nothing to the best lap, which is another reason to write none.
        let only = app.descendants(matching: .any).matching(identifier: "export.onlyOpportunityCorners").firstMatch
        reveal(only)
        only.click()
        expect(files, toContain: "lost no time", settled: true)
    }

    /// The debrief's sheet chooses both, and is ready again once it has read them.
    @MainActor
    func testTheDebriefChoosesItsLap() throws {
        openTheLaps()
        menu("Video", "Export Coaching Debrief…")
        let lap = app.popUpButtons["comparison.lap"]
        XCTAssertTrue(lap.isThere(within: Self.timeout), "No lap to choose")
        expect(lap, isNamedOnce: "Lap")
        expect(comparedWith, isNamedOnce: "Compared with")
        choosePopUpItem("Lap 2", in: lap)
        choosePopUpItem("Fastest rolling lap", in: comparedWith)
        expect(comparedWith, toRead: "Fastest rolling lap", settled: true)
        let export = app.buttons["debrief.export"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: export)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: Self.timeout * 2), .completed, "Never ready again")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "debrief.segments").firstMatch.exists)
        app.buttons["debrief.close"].click()
        menu("Edit", "Undo Change Comparison")
        menu("Edit", "Undo Change Lap to Export")
    }
}
