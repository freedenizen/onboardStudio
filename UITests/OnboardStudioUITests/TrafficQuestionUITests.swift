import XCTest

// ci-shard: 5
/// J110: a video that an earlier version saved has traffic marks of its own, or none. Once they are not its session's it
/// asks, once, whose it is to have, and until it follows the session it says so where corners are marked (#937).
final class TrafficQuestionUITests: OnboardStudioUITestCase {
    private var question: XCUIElement { app.staticTexts["trafficQuestion.title"] }
    private var detail: XCUIElement { app.staticTexts["trafficQuestion.detail"] }
    private var mark: XCUIElement { app.popUpButtons["coaching.trafficMark"] }
    private var saidInCoaching: XCUIElement { app.staticTexts["coaching.ownTraffic"] }
    private var saidInVideo: XCUIElement { app.staticTexts["comparison.ownTraffic"] }
    private var video: XCUIElement {
        // The title has the file's extension on a Mac that shows them.
        app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
    }

    @MainActor
    private func addTheLaps() {
        launch()
        addFixtureVideo()
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").isThere(within: Self.timeout), "No fixture data")
        toolbarMenu("toolbar.addObject", "Corner Callout")
        XCTAssertTrue(sidebarObject("Corner Callout").waitForExistence(timeout: Self.timeout), "No callout")
    }

    @MainActor
    private func reopenAsAnEarlierVersion() {
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        XCTAssertTrue(video.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("coaching-laps").isReady(within: Self.timeout * 2), "No data in it")
    }

    /// The biggest loss of the slow lap in Coaching, with the mark in its detail.
    @MainActor
    private func openACornerOfTheSlowLap() {
        menu("Session", "Coach…")
        showAllCorners()
        choosePopUpItem("Lap 2 — 0:44.60", in: app.popUpButtons["coaching.lap"])
        expect(app.staticTexts["coaching.headline"], toContain: "Lap 2 ", settled: true)
        let showMe = app.buttons["coaching.showMe.1"]
        XCTAssertTrue(showMe.isReady(within: Self.timeout * 2), "No opportunity for the slow lap")
        showMe.click()
        XCTAssertTrue(mark.isThere(within: Self.timeout), "No mark in the corner's detail")
    }

    @MainActor
    private func bringTheVideoForward() {
        menu("Window", video.title)
        XCTAssertTrue(sidebarObject("Corner Callout").isReady(within: Self.timeout), "The video is not in front")
    }

    /// With nothing marked anywhere it is not asked, and says that it does not follow. The first corner marked on the
    /// session has it ask. Closed, it goes on as it was, and can be changed over beside the comparison, one step of Undo.
    @MainActor
    func testAVideoLeftWithItsOwnMarksCanFollowLater() throws {
        addTheLaps()
        reopenAsAnEarlierVersion()
        openACornerOfTheSlowLap()
        XCTAssertTrue(saidInCoaching.exists, "Coaching does not say that the video has marks of its own")
        XCTAssertFalse(question.exists, "Asked with nothing marked")

        choosePopUpItem("Held Up by Traffic", in: mark)
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The first mark does not have it ask")
        expect(detail, toContain: "The session in the Logbook has 1.")
        XCTAssertTrue(app.buttons["trafficQuestion.use"].exists)
        XCTAssertFalse(app.buttons["trafficQuestion.save"].exists, "Nothing is marked in the video to save")
        bringTheVideoForward()
        app.buttons["trafficQuestion.keep"].click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "Closed, the bar stays")

        sidebarObject("Corner Callout").click()
        XCTAssertTrue(saidInVideo.waitForExistence(timeout: Self.timeout), "The video does not say whose marks it has")
        let use = app.buttons["comparison.ownTraffic.use"]
        reveal(use)
        use.click()
        XCTAssertTrue(saidInVideo.waitForNonExistence(timeout: Self.timeout * 2), "The video does not follow")
        menu("Edit", "Undo Use the Session’s Marks")
        XCTAssertTrue(saidInVideo.waitForExistence(timeout: Self.timeout * 2), "Undo did not give it its own again")
        XCTAssertFalse(question.exists, "Undo has it asked again")
    }

    /// A corner marked in the video alone is saved to the session, where Coaching has it.
    @MainActor
    func testTheSessionTakesTheVideosMarks() throws {
        addTheLaps()
        openACornerOfTheSlowLap()
        XCTAssertFalse(saidInCoaching.exists, "A new video is said to have marks of its own")
        choosePopUpItem("Held Up by Traffic", in: mark)
        expect(mark, toRead: "Held Up by Traffic", settled: true)

        // Coaching stays open on that corner. Its row in the table is not on show in a window of the default size.
        reopenAsAnEarlierVersion()
        menu("Window", "Coaching")
        XCTAssertTrue(saidInCoaching.waitForExistence(timeout: Self.timeout * 2), "Not said of the earlier video")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        XCTAssertFalse(question.exists, "Asked while both have the same marks")
        choosePopUpItem("Driven Freely", in: mark)
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "Not asked")
        expect(detail, toContain: "The video has 1 corner marked")
        expect(detail, toContain: "The session in the Logbook has none.")
        XCTAssertFalse(app.buttons["trafficQuestion.use"].exists, "The session has nothing to use")
        bringTheVideoForward()
        app.buttons["trafficQuestion.save"].click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "Saved, it still asks")

        menu("Window", "Coaching")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        XCTAssertFalse(saidInCoaching.exists, "The video that follows is said to have marks of its own")

        // The video's Undo is the video's alone.
        bringTheVideoForward()
        menu("Edit", "Undo Save Traffic Marks to the Session")
        menu("Window", "Coaching")
        XCTAssertTrue(saidInCoaching.waitForExistence(timeout: Self.timeout * 2), "The video still follows")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
    }

    /// The Logbook's Undo takes off what a video saved, and leaves the corner marked in Coaching since (#1081). Once what
    /// was saved is cleared in Coaching, there is no step left to choose, until Coaching's Undo puts it back.
    @MainActor
    func testTheLogbooksUndoLeavesACornerMarkedSince() throws {
        let undoSave = "Undo Save Traffic Marks"
        let showMe = app.buttons["coaching.showMe.1"]
        addTheLaps()
        openACornerOfTheSlowLap()
        choosePopUpItem("Held Up by Traffic", in: mark)
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        reopenAsAnEarlierVersion()
        menu("Window", "Coaching")
        XCTAssertTrue(saidInCoaching.waitForExistence(timeout: Self.timeout * 2), "Not said of the earlier video")
        choosePopUpItem("Driven Freely", in: mark)
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "Not asked")
        bringTheVideoForward()
        app.buttons["trafficQuestion.save"].click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "Saved, it still asks")

        // The slow lap has two corners to lose time in: the other is marked in Coaching.
        menu("Window", "Coaching")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        expect(app.staticTexts["coaching.headline"], toContain: "held up by traffic", settled: true)
        XCTAssertTrue(showMe.isReady(within: Self.timeout), "No other corner to mark")
        showMe.click()
        expect(mark, toRead: "Driven Freely", settled: true)
        choosePopUpItem("Held Up by Traffic", in: mark)
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        XCTAssertTrue(showMe.waitForNonExistence(timeout: Self.timeout * 2), "A corner is not marked yet")

        menu("Window", "Logbook")
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook")
        XCTAssertEqual(undoRedoTitles().undo, undoSave)
        menu("Edit", undoSave)
        menu("Window", "Coaching")
        XCTAssertTrue(showMe.isReady(within: Self.timeout * 2), "The mark that was saved is still there")
        expect(mark, toRead: "Held Up by Traffic", settled: true)

        // Put on again, and cleared in Coaching.
        showMe.click()
        expect(mark, toRead: "Driven Freely", settled: true)
        menu("Window", "Logbook")
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook")
        menu("Edit", "Redo Save Traffic Marks")
        menu("Window", "Coaching")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        choosePopUpItem("Driven Freely", in: mark)
        expect(mark, toRead: "Driven Freely", settled: true)
        menu("Window", "Logbook")
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook")
        XCTAssertNotEqual(undoRedoTitles().undo, undoSave, "A step with nothing left to take back is offered")

        // Coaching's Undo puts the mark back, and with it what there is to take back.
        menu("Window", "Coaching")
        menu("Edit", "Undo Clear Traffic Mark")
        expect(mark, toRead: "Held Up by Traffic", settled: true)
        menu("Window", "Logbook")
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook")
        XCTAssertEqual(undoRedoTitles().undo, undoSave, "The step does not come back with the mark")
        menu("Edit", undoSave)
        menu("Window", "Coaching")
        expect(mark, toRead: "Driven Freely", settled: true)
    }
}
