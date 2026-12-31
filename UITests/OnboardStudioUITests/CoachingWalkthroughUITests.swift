import XCTest

// ci-shard: 2
/// J57: be coached through a lap (#458). The Coaching window opens on a walkthrough — the lap in a
/// sentence, then its biggest losses one corner at a time with the whole of what to try, then a
/// plan of the corners the driver chose — and the full analysis is a click away as All Corners.
final class CoachingWalkthroughUITests: OnboardStudioUITestCase {
    private var step: XCUIElement { app.staticTexts["coaching.walkthrough.step"] }
    private var next: XCUIElement { app.buttons["coaching.walkthrough.next"] }
    private var back: XCUIElement { app.buttons["coaching.walkthrough.back"] }

    @MainActor
    func testTheLapItsCornersAndAPlanOneStepAtATime() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data (Laps at a Circuit)")
        XCTAssertTrue(sidebarInput("coaching-corners-at-circuit").isThere(within: Self.timeout), "No fixture data")
        menu("Video", "Coaching…")

        // The lap: chosen under Change…, said in a sentence.
        let change = app.buttons["coaching.walkthrough.change"]
        XCTAssertTrue(change.isThere(within: Self.timeout * 2), "The window did not open on the walkthrough")
        expect(step, toRead: "The Lap", settled: true)
        change.click()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout), "No lap to choose under Change…")
        choosePopUpItem("Lap 3 — 0:44.40", in: lapPicker)
        app.typeKey(.escape, modifierFlags: [])
        let headline = app.staticTexts["coaching.walkthrough.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "No sentence for the lap")
        expect(headline, toContain: "Lap 3", settled: true)

        // The slow lap loses time in two corners: one step each, what to try in full.
        next.click()
        let first = try cornerStep(number: 1, of: 2)
        // Watch says when nothing shows the corner: the project has no video (#516).
        XCTAssertTrue(
            app.staticTexts["coaching.walkthrough.noVideo"].waitForExistence(timeout: Self.timeout),
            "The corner does not say there is no video of it")
        XCTAssertFalse(app.buttons["coaching.walkthrough.watch"].exists, "Watch with nothing to play")
        let tryIt = app.checkBoxes["coaching.walkthrough.try"]
        XCTAssertTrue(tryIt.exists, "No Add to the plan for next time")
        XCTAssertEqual(tryIt.value as? Int, 1, "A corner is not chosen to try to begin with")
        tryIt.click()
        XCTAssertEqual(tryIt.value as? Int, 0)
        expectTheCornersSpeedWithAxes()

        // Back and forth keeps what was chosen.
        back.click()
        expect(step, toRead: "The Lap", settled: true)
        next.click()
        XCTAssertEqual(try cornerStep(number: 1, of: 2), first)
        XCTAssertEqual(tryIt.value as? Int, 0, "Going back forgot the choice")
        next.click()
        let second = try cornerStep(number: 2, of: 2)
        XCTAssertNotEqual(second, first, "The second corner's advice is the first's")
        let turn = try XCTUnwrap((step.value as? String)?.components(separatedBy: " · ").first)

        // The plan: only the corner still chosen, kept for the circuit and undoable.
        next.click()
        expect(step, toRead: "Plan for Next Time")
        let experiment = app.textFields["coaching.walkthrough.experiment.0"]
        XCTAssertTrue(experiment.waitForExistence(timeout: Self.timeout), "No experiment in the plan")
        XCTAssertEqual(experiment.value as? String, second, "The plan is not the chosen corner's advice")
        expect(experiment, isNamedOnce: turn)
        XCTAssertFalse(app.textFields["coaching.walkthrough.experiment.1"].exists, "An unchosen corner is planned")
        app.buttons["coaching.walkthrough.savePlan"].click()
        XCTAssertTrue(
            app.descendants(matching: .any)["coaching.walkthrough.saved"].waitForExistence(timeout: Self.timeout),
            "The plan was not saved")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Make Plan")
        undoAndRedoThePlan()

        let edited = second + " Twice."
        endTheWalk(editing: experiment, adding: " Twice.")
        walkAgainWithBothCorners()

        // All Corners shows the same plan, beside every corner.
        showAllCorners()
        XCTAssertTrue(app.staticTexts["coaching.headline"].isThere(within: Self.timeout), "No All Corners")
        let planned = app.textFields["coaching.plan.experiment.1"]
        XCTAssertTrue(planned.waitForExistence(timeout: Self.timeout), "All Corners does not show the plan")
        XCTAssertEqual(planned.value as? String, edited)
        XCTAssertFalse(app.textFields["coaching.plan.experiment.2"].exists)
    }

    /// From the Logbook, with no project: the same walkthrough, and a plan step that says where it
    /// can — or here cannot — keep the plan.
    @MainActor
    func testASessionIsWalkedThroughWithNoProjectOpen() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.isReady(within: Self.timeout))
        search.click()
        search.typeText("coaching-laps")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let row = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue)
        ).firstMatch
        XCTAssertTrue(row.isReady(within: Self.timeout), "No coaching session in the logbook")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        let coach = app.buttons["logbook.coach"]
        XCTAssertTrue(coach.isReady(within: Self.timeout), "No Coach… in the detail")
        coach.click()

        XCTAssertTrue(step.isThere(within: Self.timeout * 2), "The window did not open on the walkthrough")
        expect(step, toRead: "The Lap", settled: true)
        XCTAssertEqual(projectWindows.count, 0, "Coaching opened a project")
        // The slow lap, which has corners to go through.
        app.buttons["coaching.walkthrough.change"].click()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout), "No lap to choose under Change…")
        choosePopUpItem("Lap 2 — 0:44.60", in: lapPicker)
        app.typeKey(.escape, modifierFlags: [])
        expect(app.staticTexts["coaching.walkthrough.headline"], toContain: "Lap 2", settled: true)
        next.click()
        // The fixture day has no clip of this session: nothing to watch, and it says so (#516).
        XCTAssertTrue(
            app.staticTexts["coaching.walkthrough.noVideo"].waitForExistence(timeout: Self.timeout),
            "A corner from the Logbook does not say there is no video of it")
        for _ in 0..<6 where next.exists { next.click() }
        expect(step, toRead: "Plan for Next Time", settled: true)
        // The fixture's circuit is not one the logbook knows: it says so rather than pretending.
        let explanation = app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'does not know'")).firstMatch
        XCTAssertTrue(explanation.exists, "The plan step does not say why the plan cannot be kept")
        XCTAssertFalse(app.buttons["coaching.walkthrough.savePlan"].isEnabled, "Save Plan with nowhere to keep it")
    }

    /// The corner's speed has axes with numbers and units (#760), and VoiceOver hears them.
    @MainActor
    private func expectTheCornersSpeedWithAxes() {
        let speed = app.descendants(matching: .any).matching(identifier: "coaching.walkthrough.speedChart").firstMatch
        XCTAssertTrue(speed.exists, "No speed through the corner")
        XCTAssertTrue(speed.label.hasPrefix("Speed through turn"), speed.label)
        // The axes' units, whichever the Mac's region gives.
        let units = #" in (mph|km/h|m/s), by distance from the apex in (ft|m)$"#
        let said = speed.label.range(of: units, options: .regularExpression)
        XCTAssertNotNil(said, "The chart does not say its units: \(speed.label)")
    }

    /// A saved plan ends the walk (#760): it says so and offers Start Over, not Save Plan again; an
    /// edit brings Save Plan back; saved again, Start Over goes back to The Lap.
    @MainActor
    private func endTheWalk(editing experiment: XCUIElement, adding words: String) {
        let savePlan = app.buttons["coaching.walkthrough.savePlan"]
        let startOver = app.buttons["coaching.walkthrough.startOver"]
        XCTAssertTrue(startOver.waitForExistence(timeout: Self.timeout), "No Start Over after Save Plan")
        XCTAssertFalse(savePlan.exists, "Save Plan is offered again for the plan just saved")
        XCTAssertTrue(back.isEnabled, "Back went")
        let over = app.staticTexts["coaching.walkthrough.over"]
        XCTAssertTrue(over.exists, "Nothing says the walk is over")
        expect(over, toContain: "end of the walk", settled: true)
        // A click into a note changes nothing: still saved, still over.
        experiment.click()
        XCTAssertTrue(startOver.exists, "A click into a note, with nothing typed, unsaved the plan")
        XCTAssertFalse(savePlan.exists)
        XCTAssertTrue(over.exists)
        experiment.typeKey(.downArrow, modifierFlags: .command)
        experiment.typeText(words)
        XCTAssertTrue(savePlan.waitForExistence(timeout: Self.timeout), "No Save Plan after an edit")
        XCTAssertFalse(startOver.exists)
        savePlan.click()
        XCTAssertTrue(startOver.waitForExistence(timeout: Self.timeout), "No Start Over after saving the edit")
        undoTheSecondSave(of: experiment, saying: words)
        startOver.click()
        expect(step, toRead: "The Lap", settled: true)
    }

    /// Round again with the corner left out turned on: the plan is another one, and the one saved a minute ago is shown
    /// as saved, not as last time's (#937).
    @MainActor
    private func walkAgainWithBothCorners() {
        next.click()
        let tryIt = app.checkBoxes["coaching.walkthrough.try"]
        XCTAssertTrue(tryIt.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(tryIt.value as? Int, 0, "Start Over forgot the choice")
        tryIt.click()
        next.click()
        expect(step, toContain: "2 of 2", settled: true)
        next.click()
        expect(step, toRead: "Plan for Next Time", settled: true)
        XCTAssertTrue(
            app.textFields["coaching.walkthrough.experiment.1"].waitForExistence(timeout: Self.timeout),
            "The corner turned on is not planned")
        XCTAssertTrue(app.buttons["coaching.walkthrough.savePlan"].exists, "Another plan is said to be saved")
        let previous = app.staticTexts["coaching.walkthrough.previous"]
        XCTAssertTrue(previous.exists, "The page does not show the plan the circuit has")
        expect(previous, toRead: "Saved plan")
    }

    /// The second save taken back, the circuit has the first plan again and the page still has the second's words (#937):
    /// they are not said to be saved, and can be, with no further edit.
    @MainActor
    private func undoTheSecondSave(of experiment: XCUIElement, saying words: String) {
        let savePlan = app.buttons["coaching.walkthrough.savePlan"]
        let startOver = app.buttons["coaching.walkthrough.startOver"]
        let previous = app.staticTexts["coaching.walkthrough.previous"]
        XCTAssertFalse(previous.exists, "The plan just saved is shown a second time")
        menu("Edit", "Undo Make Plan")
        XCTAssertTrue(
            savePlan.waitForExistence(timeout: Self.timeout), "The second save taken back is said to be saved")
        XCTAssertTrue(savePlan.isEnabled)
        XCTAssertFalse(startOver.exists)
        XCTAssertFalse(app.descendants(matching: .any)["coaching.walkthrough.saved"].exists)
        XCTAssertTrue((experiment.value as? String)?.hasSuffix(words) == true, "The words went with the Undo")
        XCTAssertTrue(previous.exists, "The page does not show the plan the circuit has")
        savePlan.click()
        XCTAssertTrue(startOver.waitForExistence(timeout: Self.timeout), "The words could not be saved again")
    }

    /// Taken back, the page does not say the plan is saved; and it does again with Redo (#937).
    @MainActor
    private func undoAndRedoThePlan() {
        menu("Edit", "Undo Make Plan")
        XCTAssertTrue(
            app.buttons["coaching.walkthrough.savePlan"].waitForExistence(timeout: Self.timeout),
            "The plan taken back is still said to be saved")
        menu("Edit", "Redo Make Plan")
        XCTAssertTrue(
            app.buttons["coaching.walkthrough.startOver"].waitForExistence(timeout: Self.timeout),
            "The plan made again is not said to be saved")
    }

    /// The corner step's "Turn N · number of count", and its suggestion, which it returns.
    @MainActor
    private func cornerStep(number: Int, of count: Int, file: StaticString = #filePath, line: UInt = #line) throws
        -> String
    {
        let corner = app.staticTexts["coaching.walkthrough.corner"]
        XCTAssertTrue(corner.isThere(within: Self.timeout), "No corner step", file: file, line: line)
        expect(step, toContain: "\(number) of \(count)", settled: true)
        let suggestion = app.staticTexts["coaching.walkthrough.suggestion"]
        XCTAssertTrue(suggestion.exists, "No suggestion", file: file, line: line)
        let text = try XCTUnwrap(suggestion.value as? String, file: file, line: line)
        XCTAssertFalse(text.isEmpty, "An empty suggestion", file: file, line: line)
        XCTAssertFalse(text.hasSuffix("…"), "The suggestion is cut off: \(text)", file: file, line: line)
        return text
    }
}
