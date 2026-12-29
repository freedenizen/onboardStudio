import XCTest

// ci-shard: 3
/// J102: a video's data is worked on as its session is in the Logbook, or in the video's own way (#935).
final class VideoProcessingUITests: OnboardStudioUITestCase {
    private static let (theLogbooks, itsOwn) = ("As in the Logbook", "This Video’s Own")
    private var source: XCUIElement { app.popUpButtons["data.processingSource"] }
    private var words: XCUIElement { app.staticTexts["data.processingSource.words"] }
    private var smoothing: XCUIElement { row("data.processing.smoothing") }
    private var resample: XCUIElement { app.popUpButtons["data.resample"] }

    private func row(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Smooths the session of the video in front from the video, and comes back to it. The fixture's session has no
    /// car, so it is on the session that the window opens.
    @MainActor
    private func smoothTheSessionFromTheVideo() {
        let edit = app.buttons["data.processing.edit"]
        XCTAssertTrue(edit.isThere(within: Self.timeout), "No way to the Logbook's settings")
        reveal(edit)
        expect(edit, isNamedOnce: "Edit in the Logbook: Settings")
        edit.click()
        expectAttributeWindow()
        let explanation = app.staticTexts["processing.explanation"]
        expect(explanation, toContain: "This session only", settled: true)
        expect(explanation, toContain: "where its data file says As in the Logbook")
        choosePopUpItem("1 s", in: app.popUpButtons["processing.smoothing"])
        expect(app.staticTexts["processing.smoothing.summary"], toContain: "1 s · set here", settled: true)
        app.typeKey("`", modifierFlags: .command)
    }

    /// It follows from the start and a change in the Logbook reaches it. With its own it begins with the same, says
    /// what that does to the lap times, and Undo has it follow again.
    @MainActor
    func testAVideoFollowsItsSessionUntilItHasItsOwn() throws {
        launch()
        addFixtureData()
        selectFollowingData()
        expect(source, isNamedOnce: "Settings")
        expect(source, toRead: Self.theLogbooks)
        expect(smoothing, toContain: "Smoothing: Off")
        expect(app.buttons["data.fields.edit"], isNamedOnce: "Edit in the Logbook: Calculated Fields")
        XCTAssertFalse(resample.exists, "The Logbook's settings can be changed in the video")

        smoothTheSessionFromTheVideo()
        expect(smoothing, toContain: "Smoothing: 1 s", settled: true)
        expect(words, toContain: "leave the positions as recorded")
        expectStatus(containing: "followed the Logbook’s processing, which has changed for Smoothing", settled: true)

        choosePopUpItem(Self.itsOwn, in: source)
        XCTAssertTrue(resample.isThere(within: Self.timeout), "Its own settings cannot be changed")
        expect(resample, isNamedOnce: "Resample")
        XCTAssertFalse(smoothing.exists, "The Logbook's settings are still listed")
        expect(words, toContain: "reach the positions too", settled: true)

        menu("Edit", "Undo Use This Video’s Own Processing")
        expect(source, toRead: Self.theLogbooks, settled: true)
        expect(smoothing, toContain: "Smoothing: 1 s", settled: true)
    }

    /// One that an earlier version saved keeps its own, whatever its session has, until its driver says so.
    @MainActor
    func testAnEarlierVideoKeepsItsOwnUntilAsked() throws {
        launch()
        addFixtureData()
        selectFollowingData()
        smoothTheSessionFromTheVideo()
        expect(smoothing, toContain: "Smoothing: 1 s", settled: true)

        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("racerender-basic").isReady(within: Self.timeout), "Data not listed")
        sidebarInput("racerender-basic").click()
        XCTAssertTrue(source.waitForExistence(timeout: Self.timeout * 2), "It cannot follow the Logbook")
        expect(source, toRead: Self.itsOwn)
        XCTAssertTrue(resample.exists && !smoothing.exists, "It follows unasked")

        choosePopUpItem(Self.theLogbooks, in: source)
        expect(smoothing, toContain: "Smoothing: 1 s", settled: true)
        menu("Edit", "Undo Use the Logbook’s Processing")
        expect(source, toRead: Self.itsOwn, settled: true)
        XCTAssertTrue(resample.isThere(within: Self.timeout), "Undo did not give the video its own back")
    }
}
