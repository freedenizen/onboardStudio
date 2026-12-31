import XCTest

// ci-shard: 2
/// J35: plan the next session — the Coaching window writes three experiments from the
/// opportunities, the driver edits them, and each step is one undo (#330). The plan is the
/// circuit's, and needs no video (#937).
final class CoachingPlanUITests: OnboardStudioUITestCase {
    /// The plan is on the circuit's card at the same time, in the same rows, when the Logbook shows the circuit.
    private var coaching: XCUIElement { app.windows["Coaching"] }

    @MainActor
    func testAPlanIsMadeEditedAndUndone() throws {
        launch()
        addFixtureVideo()
        testing("More Fixtures", "Add Fixture Data (Laps at a Circuit)")
        XCTAssertTrue(sidebarInput("coaching-corners-at-circuit").isThere(within: Self.timeout), "No fixture data")

        menu("Session", "Coach…")
        try makeEditAndUndoAPlan(from: "Lap 3 — 0:44.40")
    }

    /// A plan is no part of the video it is made beside, nor is what is chosen in Coaching (#937): a saved video closes
    /// with nothing to save, and Undo is the Coaching window's own.
    @MainActor
    func testAPlanLeavesTheVideoSaved() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data (Laps at a Circuit)")
        XCTAssertTrue(sidebarInput("coaching-corners-at-circuit").isThere(within: Self.timeout), "No fixture data")
        menu("Session", "Coach…")
        showAllCorners()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout * 2), "The Coaching window did not open")
        choosePopUpItem("Lap 3 — 0:44.40", in: lapPicker)
        let makePlan = coaching.buttons["coaching.makePlan"]
        XCTAssertTrue(makePlan.isThere(within: Self.timeout * 2), "No Make a Plan button")
        expectEnabled(makePlan)
        testing("Save Project as Scratch File")
        let saved = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Saved Track Day'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: Self.timeout * 2), "Not saved")

        // The session is compared another way, and planned from.
        choosePopUpItem("Fastest rolling lap", in: coaching.popUpButtons["coaching.reference"])
        expect(coaching.staticTexts["coaching.headline"], toContain: "the rolling lap", settled: true)
        expectEnabled(makePlan)
        reveal(makePlan)
        makePlan.click()
        let line = coaching.textFields["coaching.plan.experiment.2"]
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "No plan was made")
        reveal(coaching.buttons["coaching.plan.remove.2"])
        coaching.buttons["coaching.plan.remove.2"].click()
        XCTAssertTrue(line.waitForNonExistence(timeout: Self.timeout))
        menu("Edit", "Undo Remove from Plan")
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "The window's Undo does not have the plan")

        menu("Window", saved.title)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(
            saved.waitForNonExistence(timeout: Self.timeout), "The video asks to be saved for a plan, or for the lap")
    }

    /// The same from the Logbook with no video: made, changed and taken back in the Coaching window, and on the
    /// circuit's card in the Logbook, whose Undo has it too.
    @MainActor
    func testAPlanNeedsNoVideo() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.isReady(within: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        let start = app.buttons["circuit.plan.start"]
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout), "The card does not offer to start a plan")

        // The file says no date, and its session counts on its day's: the card's last visit, which Coaching reads.
        let coach = app.buttons["circuit.plan.coach"]
        XCTAssertTrue(coach.isReady(within: Self.timeout), "The card does not offer Coaching on the last visit")
        coach.click()
        try makeEditAndUndoAPlan(from: "Lap 3 — 0:44.60")
        XCTAssertEqual(projectWindows.count, 0, "Coaching opened a video")

        // Made again, it is on the card, and taken back there it is gone from the Coaching window.
        reveal(coaching.buttons["coaching.makePlan"])
        coaching.buttons["coaching.makePlan"].click()
        XCTAssertTrue(coaching.textFields["coaching.plan.experiment.1"].waitForExistence(timeout: Self.timeout))
        menu("Window", "Logbook")
        XCTAssertTrue(start.waitForNonExistence(timeout: Self.timeout), "The card does not show the plan")
        menu("Edit", "Undo Make Plan")
        XCTAssertTrue(start.waitForExistence(timeout: Self.timeout), "The Logbook's Undo left the plan")
        menu("Window", "Coaching")
        XCTAssertTrue(
            coaching.buttons["coaching.makePlan"].waitForExistence(timeout: Self.timeout),
            "The Coaching window still shows the plan")
    }

    /// With something lost to plan from, once the lap has been read.
    @MainActor
    private func expectEnabled(_ button: XCUIElement) {
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: Self.timeout * 2), .completed, "Never enabled")
    }

    /// In a Coaching window that has opened on laps at Thunderhill, with no plan for it. `slowLap` is the one to read.
    @MainActor
    private func makeEditAndUndoAPlan(from slowLap: String) throws {
        showAllCorners()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout * 2), "The Coaching window did not open")
        choosePopUpItem(slowLap, in: lapPicker)
        let makePlan = coaching.buttons["coaching.makePlan"]
        XCTAssertTrue(makePlan.isThere(within: Self.timeout * 2), "No Make a Plan button")
        expectEnabled(makePlan)
        reveal(makePlan)
        makePlan.click()

        // The slow lap loses time in both corners: two experiments, no third.
        let first = coaching.textFields["coaching.plan.experiment.1"]
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout), "No plan was made")
        XCTAssertTrue(coaching.textFields["coaching.plan.experiment.2"].exists)
        XCTAssertFalse(coaching.textFields["coaching.plan.experiment.3"].exists)
        let suggested = first.value as? String ?? ""
        XCTAssertFalse(suggested.isEmpty, "The experiment should be worded from the opportunity")

        let provenance = coaching.staticTexts["coaching.plan.provenance"]
        expect(provenance, toContain: "Kept for Thunderhill Raceway Park", settled: true)

        // Editing commits on Return and is one undo step.
        reveal(first)
        first.click()
        first.typeKey("a", modifierFlags: .command)
        first.typeText("Brake at the 2 board.\n")
        XCTAssertEqual(first.value as? String, "Brake at the 2 board.")
        menu("Edit", "Undo Edit Plan")
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", suggested), object: first)
        XCTAssertEqual(XCTWaiter().wait(for: [restored], timeout: Self.timeout), .completed, "Undo did not restore")

        // Removing one and undoing it.
        reveal(coaching.buttons["coaching.plan.remove.2"])
        coaching.buttons["coaching.plan.remove.2"].click()
        XCTAssertTrue(coaching.textFields["coaching.plan.experiment.2"].waitForNonExistence(timeout: Self.timeout))
        menu("Edit", "Undo Remove from Plan")
        XCTAssertTrue(coaching.textFields["coaching.plan.experiment.2"].isThere(within: Self.timeout))

        // And the plan itself.
        menu("Edit", "Undo Make Plan")
        XCTAssertTrue(makePlan.waitForExistence(timeout: Self.timeout), "Undo Make Plan did not remove the plan")
    }
}
