import XCTest

// ci-shard: 4
/// J108: a video that an earlier version saved has a plan for next time that its circuit has not, and asks, once, whether
/// the circuit is to have it (#937).
final class PlanQuestionUITests: OnboardStudioUITestCase {
    private var coaching: XCUIElement { app.windows["Coaching"] }
    private var question: XCUIElement { app.staticTexts["planQuestion.title"] }
    private var detail: XCUIElement { app.staticTexts["planQuestion.detail"] }
    private var save: XCUIElement { app.buttons["planQuestion.save"] }
    private var leave: XCUIElement { app.buttons["planQuestion.leave"] }
    private var makePlan: XCUIElement { coaching.buttons["coaching.makePlan"] }
    private var firstLine: XCUIElement { coaching.textFields["coaching.plan.experiment.1"] }
    private var planInVideo: XCUIElement { coaching.staticTexts["coaching.plan.inVideo"] }
    private var video: XCUIElement {
        // The title has the file's extension on a Mac that shows them.
        app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
    }

    /// Laps at a circuit in a video, and a plan made from them in Coaching, which is in front.
    @MainActor
    private func makeThePlan() {
        launch()
        testing("More Fixtures", "Add Fixture Data (Laps at a Circuit)")
        XCTAssertTrue(sidebarInput("coaching-corners-at-circuit").isThere(within: Self.timeout), "No fixture data")
        menu("Session", "Coach…")
        showAllCorners()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout * 2), "The Coaching window did not open")
        choosePopUpItem("Lap 3 — 0:44.40", in: lapPicker)
        XCTAssertTrue(makePlan.isReady(within: Self.timeout * 2), "No Make a Plan button")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: makePlan)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: Self.timeout * 2), .completed, "Never enabled")
        reveal(makePlan)
        makePlan.click()
        XCTAssertTrue(firstLine.waitForExistence(timeout: Self.timeout), "No plan was made")
    }

    /// The video opened as an earlier version saved it, which kept the circuit's plan in it as well.
    @MainActor
    private func reopenAsAnEarlierVersion() {
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        XCTAssertTrue(video.isThere(within: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("coaching-corners-at-circuit").isReady(within: Self.timeout), "No data in it")
    }

    /// A video with the plan an earlier version kept in it, at a circuit that has lost its own since. While the circuit
    /// has that plan nothing is asked. The video is in front, and Coaching shows the circuit's plan behind it.
    @MainActor
    private func openTheEarlierVideo() {
        makeThePlan()
        reopenAsAnEarlierVersion()
        menu("Window", "Coaching")
        XCTAssertTrue(firstLine.waitForExistence(timeout: Self.timeout * 2), "Coaching does not show the plan")
        XCTAssertFalse(question.exists, "Asked of a plan the circuit has")

        // Both lines removed, the circuit has no plan.
        for line in [2, 1] {
            let remove = coaching.buttons["coaching.plan.remove.\(line)"]
            XCTAssertTrue(remove.isReady(within: Self.timeout), "No line \(line)")
            reveal(remove)
            remove.click()
            XCTAssertTrue(remove.waitForNonExistence(timeout: Self.timeout), "Line \(line) was not removed")
        }
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 2), "The earlier video is not asked")
        menu("Window", video.title)
        XCTAssertTrue(save.isReady(within: Self.timeout), "The video is not in front")
    }

    /// The bar names the circuit and says what the plan is. Saved, Coaching shows it, and Undo in the video takes it from
    /// the circuit and does not ask again.
    @MainActor
    func testTheCircuitTakesThePlan() throws {
        openTheEarlierVideo()
        expect(question, toRead: "This video has a plan for next time at Thunderhill Raceway Park")
        expect(detail, toContain: "The circuit has none.")
        expect(detail, toContain: "Turn ")
        expect(save, isNamedOnce: "Save to the Circuit")
        expect(leave, isNamedOnce: "Leave the Plan in This Video")

        save.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        expectStatus(containing: "Saved the plan for Thunderhill Raceway Park")
        XCTAssertTrue(firstLine.waitForExistence(timeout: Self.timeout), "Coaching does not show the plan")
        menu("Edit", "Undo Save Plan to the Circuit")
        XCTAssertTrue(makePlan.waitForExistence(timeout: Self.timeout), "Undo left the plan with the circuit")
        XCTAssertFalse(question.exists, "Undo asks again")
        // The way back to it is in Coaching from now on.
        expect(planInVideo, toContain: "The circuit has none.")
    }

    /// Closed, the bar is gone and the circuit has no plan.
    @MainActor
    func testThePlanIsLeftInTheVideo() throws {
        openTheEarlierVideo()
        leave.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        XCTAssertTrue(makePlan.exists, "The circuit has a plan")

        // Coaching says that the video has it, and the circuit can still take it.
        menu("Window", "Coaching")
        expect(planInVideo, toContain: "The open video has a plan of its own.")
        let saveNow = coaching.buttons["coaching.plan.inVideo.save"]
        expect(saveNow, isNamedOnce: "Save to the Circuit")
        reveal(saveNow)
        saveNow.click()
        XCTAssertTrue(firstLine.waitForExistence(timeout: Self.timeout), "The circuit did not take the plan")
        XCTAssertTrue(planInVideo.waitForNonExistence(timeout: Self.timeout), "Still offered once the circuit has it")
        menu("Edit", "Undo Save Plan to the Circuit")
        XCTAssertTrue(planInVideo.waitForExistence(timeout: Self.timeout), "Undo did not bring the way back")
        XCTAssertTrue(makePlan.exists, "Undo left the plan with the circuit")
    }

    /// Where the circuit's plan is an older one, the bar says so, saving puts the video's in its place, and Undo brings
    /// the older one back.
    @MainActor
    func testAnOlderPlanOfTheCircuitsIsReplaced() throws {
        makeThePlan()
        // A step made while the Logbook's window is open is one of its Undo too, which outlasts the video.
        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.isThere(within: Self.timeout), "No Logbook window")
        menu("Window", "Coaching")
        let provenance = coaching.staticTexts["coaching.plan.provenance"]
        expect(provenance, toContain: "against your session best")
        // Another plan, from another comparison so that the two can be told apart. By then the first is seconds old,
        // which is as closely as a plan is dated.
        choosePopUpItem("Fastest rolling lap", in: coaching.popUpButtons["coaching.reference"])
        expect(coaching.staticTexts["coaching.headline"], toContain: "the rolling lap", settled: true)
        let startOver = coaching.buttons["coaching.plan.startOver"]
        XCTAssertTrue(startOver.isReady(within: Self.timeout), "No Start Over")
        reveal(startOver)
        startOver.click()
        expect(provenance, toContain: "against the rolling lap", settled: true)

        reopenAsAnEarlierVersion()
        menu("Window", "Logbook")
        menu("Edit", "Undo Make Plan")
        menu("Window", video.title)
        expect(detail, toContain: "The circuit has an older one", settled: true)
        XCTAssertTrue(save.isReady(within: Self.timeout), "The video is not in front")
        save.click()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.timeout), "The question is still there")
        menu("Window", "Coaching")
        expect(provenance, toContain: "against the rolling lap", settled: true)
        // Saved in the video, it is taken back there.
        menu("Window", video.title)
        menu("Edit", "Undo Save Plan to the Circuit")
        expect(provenance, toContain: "against your session best", settled: true)
    }
}
