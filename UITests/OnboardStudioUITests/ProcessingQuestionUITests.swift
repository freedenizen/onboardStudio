import XCTest

// ci-shard: 2
/// J103: a video that an earlier version saved is asked, once, whose processing its data is to have (#935).
final class ProcessingQuestionUITests: OnboardStudioUITestCase {
    private static let (theLogbooks, itsOwn) = ("As in the Logbook", "This Video’s Own")
    private var question: XCUIElement { app.staticTexts["processingQuestion.title"] }
    private var detail: XCUIElement { app.staticTexts["processingQuestion.detail"] }
    private var use: XCUIElement { app.buttons["processingQuestion.use"] }
    private var save: XCUIElement { app.buttons["processingQuestion.save"] }
    private var keep: XCUIElement { app.buttons["processingQuestion.keep"] }
    private var source: XCUIElement { app.popUpButtons["data.processingSource"] }
    private var resample: XCUIElement { app.popUpButtons["data.resample"] }

    private func row(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A video whose data is resampled in it, as its session is not, saved by an earlier version and open again with
    /// the data file selected. Before that it is not asked: its driver chose This Video's Own.
    ///
    /// Without a clip there is nothing to play, and the playhead stays at 0.
    @MainActor
    private func openTheEarlierVideo(withClip: Bool = false) {
        launch()
        if withClip { addFixtureVideo() }
        addFixtureData()
        selectFollowingData()
        choosePopUpItem(Self.itsOwn, in: source)
        choosePopUpItem("10 Hz", in: resample)
        expect(resample, toRead: "10 Hz", settled: true)
        XCTAssertFalse(question.exists, "A video is asked though its driver chose its own")

        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("racerender-basic").isReady(within: Self.timeout), "Data not listed")
        sidebarInput("racerender-basic").click()
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The earlier video is not asked")
        expect(source, toRead: Self.itsOwn)
        expect(resample, toRead: "10 Hz")
    }

    /// The bar says what differs and what an answer does, and its controls are named. The Logbook's is taken, Undo gives
    /// the video its own back, and it is not asked again.
    @MainActor
    func testTheVideoTakesTheLogbooks() throws {
        openTheEarlierVideo()
        expect(question, toContain: "“racerender-basic” is not worked on as its session is in the Logbook")
        expect(detail, toContain: "Resampling is set another way there")
        expect(detail, toContain: "the map’s line and the lap times can change")
        expect(use, isNamedOnce: "Use the Logbook’s")
        expect(save, isNamedOnce: "Save to the Session")
        expect(keep, isNamedOnce: "Keep This Video’s Own Processing")

        use.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expect(source, toRead: Self.theLogbooks)
        expect(row("data.processing.resampling"), toContain: "Resampling: As recorded")
        expectStatus(containing: "Its positions are as recorded again", settled: true)

        menu("Edit", "Undo Use the Logbook’s Processing")
        expect(source, toRead: Self.itsOwn, settled: true)
        expect(resample, toRead: "10 Hz", settled: true)
        XCTAssertFalse(question.exists, "Undo asks again")
    }

    /// The session takes the video's, and the video follows it. The video's Undo leaves the session's; that is taken back
    /// in the Attributes window.
    @MainActor
    func testTheSessionTakesTheVideos() throws {
        openTheEarlierVideo()
        save.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expect(source, toRead: Self.theLogbooks)
        expect(row("data.processing.resampling"), toContain: "Resampling: 10 Hz")
        expectStatus(containing: "has this video’s processing now", settled: true)

        let edit = app.buttons["data.processing.edit"]
        reveal(edit)
        edit.click()
        expectAttributeWindow()
        let summary = app.staticTexts["processing.resampling.summary"]
        expect(summary, toContain: "10 Hz · set here", settled: true)
        // Off is said too, over whatever its car is given later.
        expect(app.staticTexts["processing.smoothing.summary"], toContain: "Off · set here")
        app.typeKey("`", modifierFlags: .command)
        menu("Edit", "Undo Use the Logbook’s Processing")
        expect(source, toRead: Self.itsOwn, settled: true)
        XCTAssertFalse(question.exists, "Undo asks again")

        menu("Window", "Attributes")
        expect(summary, toContain: "10 Hz · set here", settled: true)
        menu("Edit", "Undo Change Processing")
        expect(summary, toContain: "As recorded · by default", settled: true)
    }

    /// Closed, the video keeps its own and the inspector still offers the Logbook's. Opening the video alone leaves
    /// nothing to save; that the question was closed is saved.
    @MainActor
    func testClosingTheQuestionKeepsTheVideosOwn() throws {
        openTheEarlierVideo()
        keep.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expectStatus(containing: "keeps its own processing in this video", settled: true)
        expect(source, toRead: Self.itsOwn)
        expect(resample, toRead: "10 Hz")

        app.typeKey("w", modifierFlags: .command)
        let dontSave = app.windows.sheets.buttons["Don’t Save"]
        XCTAssertTrue(dontSave.isReady(within: Self.timeout), "What was answered would be lost unsaid")
        dontSave.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout))
    }

    /// With the question up and nothing answered, the window closes without asking to save.
    @MainActor
    func testTheQuestionAloneLeavesNothingToSave() throws {
        openTheEarlierVideo()
        app.typeKey("w", modifierFlags: .command)
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.waitForNonExistence(timeout: Self.timeout), "Asked to save though nothing was changed")
    }

    /// The inspector answers it too: the pop-up, and a setting changed there with the question up.
    @MainActor
    func testChoosingInTheInspectorAnswersTheQuestion() throws {
        openTheEarlierVideo()
        choosePopUpItem("25 Hz", in: resample)
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "It asks about what was just set")
        expect(resample, toRead: "25 Hz", settled: true)
        expect(source, toRead: Self.itsOwn)

        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The earlier video is not asked")
        sidebarInput("racerender-basic").click()
        expect(source, toRead: Self.itsOwn, settled: true)
        choosePopUpItem(Self.theLogbooks, in: source)
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expect(source, toRead: Self.theLogbooks, settled: true)
    }

    /// A file split at the playhead is one question, and both halves follow in one step of Undo.
    @MainActor
    func testTheHalvesOfASplitFileAreAskedAboutOnce() throws {
        openTheEarlierVideo(withClip: true)
        // The clip is read after the window opens, and until then there is nothing to step through.
        repeatUntil(
            transportTime, matches: NSPredicate(format: "value != %@", "0:00.00"),
            "The playhead did not leave the start"
        ) {
            for _ in 0..<5 { app.typeKey(".", modifierFlags: []) }
        }
        menu("Video", "Split at Playhead")
        expectStatus(containing: "Split racerender-basic at the playhead")
        XCTAssertTrue(sidebarInput("racerender-basic 2").isReady(within: Self.timeout), "No second half")
        expect(question, toContain: "“racerender-basic” (in 2 parts) is not worked on", settled: true)
        use.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The other half is asked about")
        for half in ["racerender-basic", "racerender-basic 2"] {
            sidebarInput(half).click()
            expect(source, toRead: Self.theLogbooks, settled: true)
        }
        menu("Edit", "Undo Use the Logbook’s Processing")
        for half in ["racerender-basic 2", "racerender-basic"] {
            sidebarInput(half).click()
            expect(source, toRead: Self.itsOwn, settled: true)
        }
        XCTAssertFalse(question.exists, "Undo asks again")
    }
}
