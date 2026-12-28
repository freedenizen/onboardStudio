import XCTest

// ci-shard: 2
/// J98: a video has its session's laps and sectors, and follows when they are changed in the Logbook (#934); and J100:
/// one with laps of its own saves what it has for the circuit, by the Logbook. The three sessions of the fixture day are
/// at one circuit, one timed by its file and two by nothing.
final class VideoLapsFollowUITests: CircuitTimingTestCase {
    /// One of the controls that set the laps in the video, which only a file with laps of its own has.
    private var suggest: XCUIElement { app.buttons["data.suggestStartFinish"] }

    /// The sheet on the video's session, from the video.
    @MainActor
    private func openTheSheet() {
        reveal(edit)
        edit.click()
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "Edit in Logbook… opened no sheet")
    }

    /// The editor in front again.
    @MainActor
    private func backToTheVideo() {
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout * 2), "The sheet is still up")
        app.typeKey("`", modifierFlags: .command)
    }

    @MainActor
    func testAVideoFollowsItsSessionsSectors() throws {
        makeAVideo(ofOneItsFileTimes: true)
        expect(timedBy, toContain: "The file's laps")
        expect(splitInto, toContain: "3, of equal length", settled: true)
        XCTAssertFalse(suggest.exists, "The laps can be set in the video too")

        openTheSheet()
        choose("Gates I Place", inPopUpShowing: "Equal Distances")
        let gate = app.descendants(matching: .any)["startFinish.gate.2"].firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: Self.timeout), "No gates where the sectors begin")
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.addGate"].click()
        expect(outcome, toContain: "split into 4 sectors.")
        pressDone()
        backToTheVideo()
        expectStatus(containing: "This video followed the Logbook, where the sectors changed.")
        expect(splitInto, toContain: "3 gates")
        expect(timedBy, toContain: "The file's laps", settled: true)
    }

    /// Nothing times the session: the video proposes a line for itself, until the circuit has one.
    @MainActor
    func testAVideoTakesTheLineOnceItsSessionHasOne() throws {
        makeAVideo(ofOneItsFileTimes: false)
        XCTAssertTrue(suggest.waitForExistence(timeout: Self.timeout), "The video cannot set laps the Logbook has not")
        XCTAssertFalse(timedBy.exists, "The Logbook times a session it has no line for")
        // The video has proposed a line, for itself: without one there is none to place on the map.
        XCTAssertTrue(
            app.descendants(matching: .any)["data.placeStartFinish"].firstMatch.isThere(within: Self.timeout),
            "The video proposed no line")
        expect(app.staticTexts["data.nothingTimesIt"], toContain: "Nothing times this session in the Logbook yet")
        // Its circuit is known, so what is set here can be kept for it.
        expect(
            app.staticTexts["data.nothingTimesIt"],
            toContain: "To keep it for the circuit, choose Save Start/Finish, Sectors and Corner Names for This Track.",
            settled: true)

        openTheSheet()
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "No line was placed")
        pressDone()
        backToTheVideo()
        expect(timedBy, toContain: "The circuit's line", settled: true)
        XCTAssertFalse(suggest.exists, "The laps can still be set in the video")
    }

    // MARK: - What a video saves for its circuit

    private var save: XCUIElement { app.buttons["data.saveTrack"] }

    /// The question over the video, which is a sheet of its window.
    @MainActor
    private func answer(_ button: String) {
        let choice = app.sheets.buttons[button].firstMatch
        XCTAssertTrue(choice.isReady(within: Self.timeout * 2), "No “\(button)” in the question")
        choice.click()
        XCTAssertTrue(choice.waitForNonExistence(timeout: Self.timeout), "The question is still there")
    }

    /// How wide `words` are on one line of a control.
    private func width(of words: String) -> CGFloat {
        (words as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
    }

    /// At the width the inspector opens with (#1026). A title that is cut off is whole in the accessibility tree, so
    /// the button is measured: it is as wide as its title, or has a second line for it.
    @MainActor
    private func expectTheTrackToReadInFull() {
        let configuration = app.textFields["data.configuration"]
        reveal(configuration)
        XCTAssertEqual(configuration.label, "Configuration", "The field is not named once")
        XCTAssertEqual(configuration.placeholderValue, "The usual layout", "The hint is not in the field")
        XCTAssertGreaterThanOrEqual(
            configuration.frame.width, width(of: "The usual layout").rounded(.down), "The hint does not fit its field")

        let title = "Save Start/Finish, Sectors and Corner Names for This Track"
        reveal(save)
        XCTAssertEqual(save.label, title)
        let oneLine = app.buttons["Not This Circuit"].firstMatch.frame.height
        XCTAssertGreaterThan(oneLine, 0, "No button of one line to measure by")
        XCTAssertTrue(
            save.frame.width >= width(of: title) || save.frame.height > oneLine * 1.4,
            "The button's title is cut off: \(save.frame)")
    }

    /// A video from an earlier version, whose sectors are its own, saves them for the circuit: it is asked first, the
    /// Logbook's sessions have them, and the Logbook undoes it.
    @MainActor
    func testAVideoSavesItsSectorsForTheCircuitAndTheLogbookUndoesIt() throws {
        makeAVideo(ofOneItsFileTimes: true)
        XCTAssertFalse(save.exists, "A video that has its session's laps can save others for the circuit")
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.isThere(within: Self.timeout * 2), "Not reopened")
        let data = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'input.'")).firstMatch
        XCTAssertTrue(data.isReady(within: Self.timeout), "The video has no data file")
        data.click()
        XCTAssertTrue(save.waitForExistence(timeout: Self.timeout * 2), "The earlier video cannot save what it has")
        expectTheTrackToReadInFull()

        choose("On the straights", inPopUpShowing: "Equal distances")
        reveal(save)
        save.click()
        let reaches = "Splits 1 session here into these sectors"
        let words = app.sheets.staticTexts.matching(
            NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", reaches, reaches)
        ).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: Self.timeout * 2), "The question does not say what changes")
        XCTAssertTrue(
            text(of: words).contains("Videos that follow them change too."), "It does not say that the videos follow")
        answer("Cancel")
        save.click()
        answer("Save")
        expectStatus(containing: "Open the Logbook to undo this.")

        menu("Window", "Logbook")
        let summary = app.staticTexts["logbook.circuitTiming.summary"]
        XCTAssertTrue(summary.isThere(within: Self.timeout), "The Logbook does not say what the video did")
        expect(summary, toContain: "Saved the sectors for Thunderhill Raceway Park from a video.", settled: true)
        let undo = app.buttons["logbook.circuitTiming.undo"]
        XCTAssertEqual(
            undo.label.isEmpty ? undo.title : undo.label, "Undo the Change to Thunderhill Raceway Park")
        showTheCard()
        expect(card, toRead: "No start/finish line yet; sectors: 3, divided on the straights.")
        // The keyboard's own way, which is the Logbook's Undo and not the video's.
        XCTAssertTrue(
            app.menuBars.menuBarItems["Edit"].menus.menuItems["Undo Save Start/Finish, Sectors and Turns"]
                .waitForExistence(timeout: Self.timeout), "The Logbook's Undo does not name it")
        app.typeKey("z", modifierFlags: .command)
        expect(card, toRead: "No start/finish line yet; sectors: 3, of equal length.")
        XCTAssertTrue(summary.waitForNonExistence(timeout: Self.timeout), "The bar speaks of what was undone")
    }
}
