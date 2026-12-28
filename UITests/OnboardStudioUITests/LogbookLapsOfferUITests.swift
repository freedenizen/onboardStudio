import XCTest

// ci-shard: 3
/// J99: a video from an earlier version takes its session's laps and sectors when its driver says so, having read what
/// that changes (#934). The session is one its file times, so what changes is how its laps are divided.
final class LogbookLapsOfferUITests: CircuitTimingTestCase {
    private var offer: XCUIElement { app.buttons["data.useLogbookLaps"] }
    private var suggest: XCUIElement { app.buttons["data.suggestStartFinish"] }

    /// The question, which is a sheet of the video's window.
    @MainActor
    private func answer(_ button: String) {
        let choice = app.sheets.buttons[button].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: Self.timeout * 2), "No “\(button)” in the question")
        choice.click()
        XCTAssertTrue(choice.waitForNonExistence(timeout: Self.timeout), "The question is still there")
    }

    /// The session's sectors become three gates, in the sheet that is up.
    @MainActor
    private func addAGate() {
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "No sheet on the session")
        choose("Gates I Place", inPopUpShowing: "Equal Distances")
        let gate = app.descendants(matching: .any)["startFinish.gate.2"].firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: Self.timeout), "No gates where the sectors begin")
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.1)
        app.buttons["startFinish.addGate"].click()
        expect(outcome, toContain: "split into 4 sectors.")
        pressDone()
    }

    /// A corner's name has one label and its hint is inside the field, not a second label beside it: the row read
    /// "Corner 1 · right · 1" before an empty field (#1028).
    @MainActor
    private func expectTheCornerNamesToHoldTheirHints() {
        let corners = app.disclosureTriangles.matching(
            NSPredicate(format: "label ENDSWITH ' found' OR title ENDSWITH ' found'")
        ).firstMatch
        XCTAssertTrue(corners.waitForExistence(timeout: Self.timeout), "The earlier video lists no corners")
        reveal(corners)
        open(corners)
        let name = app.textFields["Corner 1 name"]
        XCTAssertTrue(name.waitForExistence(timeout: Self.timeout), "The first corner has no field for its name")
        XCTAssertEqual(name.placeholderValue, "1", "The hint is not in the field")
    }

    @MainActor
    func testAnEarlierVideoTakesItsSessionsSectorsWhenAsked() throws {
        makeAVideo(ofOneItsFileTimes: true)
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.waitForExistence(timeout: Self.timeout * 2), "Not reopened")
        let data = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'input.'")).firstMatch
        XCTAssertTrue(data.waitForExistence(timeout: Self.timeout), "The video has no data file")
        data.click()
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "The earlier video is offered nothing")
        XCTAssertTrue(suggest.exists, "The earlier video lost its own controls")
        expectTheCornerNamesToHoldTheirHints()

        // Timed and divided alike so far: there is nothing to ask about.
        reveal(offer)
        offer.click()
        expectStatus(containing: "is timed and divided the same in the Logbook")
        XCTAssertTrue(splitInto.waitForExistence(timeout: Self.timeout), "It does not follow")
        XCTAssertFalse(app.sheets.firstMatch.exists, "It asked about nothing")
        menu("Edit", "Undo Use the Logbook's Laps")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "Undo did not take that back")

        // Changed in the Logbook, which does not reach it.
        menu("Window", "Logbook")
        XCTAssertTrue(timing.waitForExistence(timeout: Self.timeout), "The session is not chosen any more")
        menu("Session", "Start/Finish and Sectors…")
        addAGate()
        app.typeKey("`", modifierFlags: .command)
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "The offer has gone")
        XCTAssertFalse(splitInto.exists, "The Logbook's sectors reached it unasked")

        reveal(offer)
        offer.click()
        let words = app.sheets.staticTexts.matching(
            NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "by 3 gates", "by 3 gates")
        ).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: Self.timeout * 2), "The question does not say what changes")
        answer("Cancel")
        XCTAssertTrue(offer.exists && suggest.exists, "Cancel changed the video")

        offer.click()
        answer("Use the Logbook's")
        expect(splitInto, toContain: "3 gates")
        expect(timedBy, toContain: "The file's laps")
        XCTAssertTrue(offer.waitForNonExistence(timeout: Self.timeout), "Offered again")

        menu("Edit", "Undo Use the Logbook's Laps")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "Undo did not give back the video's own")
        XCTAssertTrue(splitInto.waitForNonExistence(timeout: Self.timeout), "Undo left the session's sectors")
        menu("Edit", "Redo Use the Logbook's Laps")
        expect(splitInto, toContain: "3 gates")
        XCTAssertTrue(offer.waitForNonExistence(timeout: Self.timeout), "Redo did not have it follow again")
    }
}
