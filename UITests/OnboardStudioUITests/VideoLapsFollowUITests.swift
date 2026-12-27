import XCTest

// ci-shard: 2
/// J98: a video has its session's laps and sectors, and follows when they are changed in the Logbook (#934). The three
/// sessions of the fixture day are at one circuit, one timed by its file and two by nothing.
final class VideoLapsFollowUITests: CircuitTimingTestCase {
    // A row combined into one element is no static text: it is found by its identifier alone.
    private var timedBy: XCUIElement { app.descendants(matching: .any)["data.lapsTimedBy"].firstMatch }
    private var splitInto: XCUIElement { app.descendants(matching: .any)["data.sectorsSplitInto"].firstMatch }
    /// One of the controls that set the laps in the video, which only a file with laps of its own has.
    private var suggest: XCUIElement { app.buttons["data.suggestStartFinish"] }
    private var edit: XCUIElement { app.buttons["data.editInLogbook"] }

    /// A new video of the first session that is, or is not, timed by its file, with its data file in the inspector.
    @MainActor
    private func makeAVideo(ofOneItsFileTimes: Bool) {
        showTheCircuit()
        showTheSessions()
        let index = (0..<3).first { index in
            choose(index)
            // The detail can still be of the row before.
            usleep(500_000)
            return (text(of: timing) == "The file's laps") == ofOneItsFileTimes
        }
        XCTAssertNotNil(index, "No such session in the fixture day")
        pressSplitButton(sessionNewProject)
        let data = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'input.'")).firstMatch
        XCTAssertTrue(data.waitForExistence(timeout: Self.timeout * 2), "The video has no data file")
        data.click()
        XCTAssertTrue(edit.waitForExistence(timeout: Self.timeout * 2), "No way from the video to the Logbook")
    }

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
        expect(splitInto, toContain: "3, of equal length")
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
        expect(timedBy, toContain: "The file's laps")
    }

    /// Nothing times the session: the video proposes a line for itself, until the circuit has one.
    @MainActor
    func testAVideoTakesTheLineOnceItsSessionHasOne() throws {
        makeAVideo(ofOneItsFileTimes: false)
        XCTAssertTrue(suggest.waitForExistence(timeout: Self.timeout), "The video cannot set laps the Logbook has not")
        XCTAssertFalse(timedBy.exists, "The Logbook times a session it has no line for")
        // The video has proposed a line, for itself: without one there is none to place on the map.
        XCTAssertTrue(
            app.descendants(matching: .any)["data.placeStartFinish"].firstMatch.waitForExistence(timeout: Self.timeout),
            "The video proposed no line")
        expect(app.staticTexts["data.nothingTimesIt"], toContain: "Nothing times this session in the Logbook yet")

        openTheSheet()
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "No line was placed")
        pressDone()
        backToTheVideo()
        expect(timedBy, toContain: "The circuit's line")
        XCTAssertFalse(suggest.exists, "The laps can still be set in the video")
    }
}
