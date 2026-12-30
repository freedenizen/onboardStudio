import XCTest

// ci-shard: 5
/// J107: a video that an earlier version saved is asked, once, whose line-up its session's second logger is to have
/// (#936).
final class LineUpQuestionUITests: OnboardStudioUITestCase {
    private static let (theLogbooks, itsOwn) = ("As in the Logbook", "This Video’s Own")
    private var question: XCUIElement { app.staticTexts["lineUpQuestion.title"] }
    private var detail: XCUIElement { app.staticTexts["lineUpQuestion.detail"] }
    private var use: XCUIElement { app.buttons["lineUpQuestion.use"] }
    private var save: XCUIElement { app.buttons["lineUpQuestion.save"] }
    private var keep: XCUIElement { app.buttons["lineUpQuestion.keep"] }
    private var source: XCUIElement { app.popUpButtons["sync.loggerSource"] }
    private var words: XCUIElement { app.staticTexts["sync.loggerSource.words"] }
    private var startPosition: XCUIElement { app.textFields["sync.startPosition"] }

    /// Types where the second file starts, which is selected.
    @MainActor
    private func place(at seconds: String) {
        XCTAssertTrue(startPosition.waitForExistence(timeout: Self.timeout), "It cannot be moved here")
        reveal(startPosition)
        startPosition.click()
        expectKeyboardFocus(in: startPosition, "The start position")
        app.typeKey("a", modifierFlags: .command)
        app.typeText("\(seconds)\r")
        expect(startPosition, toRead: seconds, settled: true)
    }

    /// A video that has the pair's ECU file 15 s into the first, where the Logbook has it 17.5 s, saved by an earlier
    /// version and open again with that file selected. Before that it is not asked: its driver chose This Video's Own.
    @MainActor
    private func openTheEarlierVideo() {
        launch()
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        answerWhoseFile(Self.ecuFile, with: "This Session")
        XCTAssertTrue(sidebarInput("line-up-ecu").isReady(within: Self.timeout), "Second file not listed")
        sidebarInput("line-up-ecu").click()
        expect(words, toContain: "by RPM", settled: true)
        choosePopUpItem(Self.itsOwn, in: source)
        place(at: "-15")
        XCTAssertFalse(question.exists, "A video is asked though its driver chose its own")

        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("line-up-ecu").isReady(within: Self.timeout), "Second file not listed")
        sidebarInput("line-up-ecu").click()
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The earlier video is not asked")
        expect(source, toRead: Self.itsOwn)
        expect(startPosition, toRead: "-15")
    }

    /// The bar says where the Logbook has the file and what an answer does, and its controls are named. The Logbook's is
    /// taken, Undo gives the video its own back, and it is not asked again.
    @MainActor
    func testTheVideoTakesTheLogbooks() throws {
        openTheEarlierVideo()
        expect(question, toContain: "“line-up-ecu” is not lined up as its session is in the Logbook")
        expect(detail, toContain: "2.50 s later than here")
        expect(use, isNamedOnce: "Use the Logbook’s")
        expect(save, isNamedOnce: "Save to the Session")
        expect(keep, isNamedOnce: "Keep This Video’s Own Line-Up")

        use.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expect(source, toRead: Self.theLogbooks)
        expect(words, toContain: "by RPM", settled: true)
        menu("Edit", "Undo Use the Logbook’s Line-Up")
        expect(source, toRead: Self.itsOwn, settled: true)
        expect(startPosition, toRead: "-15", settled: true)
        XCTAssertFalse(question.exists, "Undo asks again")
    }

    /// The session takes the video's, and the video follows it. The Logbook's window, opened only then, has the step in
    /// its Undo, and the video follows that too.
    @MainActor
    func testTheSessionTakesTheVideos() throws {
        openTheEarlierVideo()
        save.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expect(source, toRead: Self.theLogbooks)
        expect(words, toContain: "by hand", settled: true)
        expectStatus(containing: "has this video’s line-up now", settled: true)

        let there = app.buttons["sync.loggerInLogbook"]
        reveal(there)
        there.click()
        expectLineUp(says: "Lined up by hand")
        undoInLogbook("Line Up \(Self.ecuFile)")
        expectLineUp(says: "Lined up by RPM")
        repeatUntil(source, matches: NSPredicate(format: "hittable == true"), "The video is not in front") {
            app.typeKey("`", modifierFlags: .command)
        }
        expect(words, toContain: "by RPM", settled: true)
    }

    /// Closed, the video keeps its own, and that it was closed is there to be saved. Placing the file in the inspector is
    /// an answer too.
    @MainActor
    func testClosingTheQuestionOrPlacingTheFileKeepsTheVideosOwn() throws {
        openTheEarlierVideo()
        place(at: "-14")
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "It asks about what was just set")

        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The earlier video is not asked")
        sidebarInput("line-up-ecu").click()
        keep.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expectStatus(containing: "keeps its own line-up in this video", settled: true)
        expect(source, toRead: Self.itsOwn)
        expect(startPosition, toRead: "-14")

        app.typeKey("w", modifierFlags: .command)
        let dontSave = app.windows.sheets.buttons["Don’t Save"]
        XCTAssertTrue(dontSave.isReady(within: Self.timeout), "What was answered would be lost unsaid")
        dontSave.click()
        XCTAssertTrue(source.waitForNonExistence(timeout: Self.timeout), "The window did not close")
    }
}
