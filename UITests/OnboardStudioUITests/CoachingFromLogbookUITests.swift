import XCTest

// ci-shard: 1
/// J49: a logbook session is coached with no project open — the window reads its file, offers
/// the references, keeps the choices on the entry, and exports the sheet (#396).
final class CoachingFromLogbookUITests: OnboardStudioUITestCase {
    @MainActor
    func testASessionIsCoachedWithNoProjectOpen() throws {
        selectTheCoachingSession()
        XCTAssertEqual(projectWindows.count, 0, "Still no project")
        pressCoach()

        // The window reads the session: a headline and the corner table.
        let headline = app.staticTexts["coaching.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "No coaching reading")
        expect(headline, toContain: "against your session best", settled: true)
        // The fixture's circuit is not one that is known: no plan, and what to do about it (#937).
        XCTAssertFalse(app.buttons["coaching.makePlan"].exists, "A plan with no circuit to keep it for")
        expect(app.staticTexts["coaching.plan.needsCircuit"], toContain: "Choose the circuit", settled: true)
        XCTAssertEqual(projectWindows.count, 0, "Coaching opened no project")

        // Where a corner would be compared in the picture, a video can be made (#937).
        showACornerOfTheSlowLap()
        XCTAssertTrue(makeVideo.isReady(within: Self.timeout), "No Make a Video beside the corner")
        expect(makeVideo, isNamedOnce: "Make a Video")

        // A choice is kept on the entry: the fastest rolling lap, read again after a round trip.
        let reference = app.popUpButtons["coaching.reference"]
        XCTAssertTrue(reference.isThere(within: Self.timeout))
        choosePopUpItem("Fastest rolling lap", in: reference)
        let rolling = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS[c] 'rolling'"), object: reference)
        XCTAssertEqual(XCTWaiter().wait(for: [rolling], timeout: Self.timeout), .completed)
        expect(headline, toContain: "the rolling lap", settled: true)

        // A step of the window's Undo, each by its name (#937).
        menu("Edit", "Undo Change Coaching Reference")
        expect(headline, toContain: "against your session best", settled: true)
        menu("Edit", "Redo Change Coaching Reference")
        expect(headline, toContain: "the rolling lap", settled: true)

        // The sheet writes from here too, with no project: the export directory takes it.
        menu("File", "Export Coaching Sheet as Markdown…")
        let message = app.staticTexts["coaching.message"]
        XCTAssertTrue(message.isThere(within: Self.timeout), "No word of the export")
        expect(message, toContain: "Exported the coaching sheet", settled: true)
        let written = try FileManager.default.contentsOfDirectory(atPath: Self.exportDirectory.path)
        XCTAssertTrue(written.contains { $0.hasSuffix(".md") }, "No Markdown written: \(written)")
    }

    private var makeVideo: XCUIElement { app.buttons["coaching.makeProject"] }

    /// The slow lap, and its biggest loss chosen, whose detail opens beside the table.
    @MainActor
    private func showACornerOfTheSlowLap() {
        choosePopUpItem("Lap 2 — 0:44.60", in: app.popUpButtons["coaching.lap"])
        expect(app.staticTexts["coaching.headline"], toContain: "Lap 2 ", settled: true)
        let showMe = app.buttons["coaching.showMe.1"]
        XCTAssertTrue(showMe.isReady(within: Self.timeout * 2), "No opportunity for the slow lap")
        showMe.click()
        XCTAssertTrue(app.staticTexts["Time lost by phase"].isThere(within: Self.timeout), "No corner's detail")
    }

    /// #462: with a video of the session open, Coaching has its picture, and nothing offers a second one.
    @MainActor
    func testCoachFindsTheVideoOpenOnTheSession() throws {
        selectTheCoachingSession()
        newProjectFromTheSession()
        menu("Window", "Logbook")
        pressCoach()

        XCTAssertTrue(app.staticTexts["coaching.headline"].isThere(within: Self.timeout * 2), "No reading")
        showACornerOfTheSlowLap()
        XCTAssertFalse(makeVideo.exists, "A video is offered beside the one open")

        // With data alone it has nothing to play, and the corner says so (#1080). Given a clip, Show Me takes it there.
        let noClip = app.staticTexts["coaching.noClip"]
        XCTAssertTrue(noClip.isThere(within: Self.timeout), "Show Me moved nothing, and nothing says why")
        expect(noClip, toContain: "The video has no clip, so it cannot show this corner.")
        XCTAssertTrue(app.buttons["coaching.addClip"].isEnabled, "No clip can be added from there")
        let traffic = app.staticTexts["coaching.trafficSuggestion"]
        XCTAssertTrue(traffic.isThere(within: Self.timeout), "No Traffic? card beside the corner")
        expect(traffic, toContain: "If a car was in the way, mark it")
        menu("Window", projectWindows.firstMatch.title)
        addFixtureVideo()
        XCTAssertEqual(transportTime.value as? String, "0:00.00")
        menu("Window", "Coaching")
        app.buttons["coaching.showMe.1"].click()
        XCTAssertFalse(makeVideo.exists, "A video is offered beside the one open")
        XCTAssertFalse(noClip.exists, "The video is still said to have no clip")
        expect(traffic, toContain: "If the clip shows a car in the way, mark it")
        let moved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", "0:00.00"), object: transportTime)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: Self.timeout), .completed, "The playhead did not move")
        XCTAssertEqual(projectWindows.count, 1, "A second video")
    }

    /// #937: a video made from Coaching is found by the window, which goes on reading the session as it was chosen;
    /// from the video, Session ▸ Coach… comes back to the same.
    @MainActor
    func testAVideoMadeInCoachingIsItsPicture() throws {
        selectTheCoachingSession()
        pressCoach()
        let headline = app.staticTexts["coaching.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "No coaching reading")
        choosePopUpItem("Fastest rolling lap", in: app.popUpButtons["coaching.reference"])
        expect(headline, toContain: "the rolling lap", settled: true)
        showACornerOfTheSlowLap()
        XCTAssertTrue(makeVideo.isReady(within: Self.timeout), "No Make a Video beside the corner")
        makeVideo.click()

        XCTAssertTrue(projectWindows.firstMatch.isThere(within: Self.timeout * 2), "No video")
        XCTAssertTrue(sidebarInput("coaching-laps").waitForExistence(timeout: Self.timeout * 2), "No data in it")
        XCTAssertTrue(makeVideo.waitForNonExistence(timeout: Self.timeout * 2), "The window does not find the video")
        expect(headline, toContain: "Lap 2 ")
        expect(headline, toContain: "the rolling lap")

        // What was chosen before the video was there is still the window's to take back.
        menu("Window", "Coaching")
        menu("Edit", "Undo Change Coaching Lap")
        menu("Edit", "Undo Change Coaching Reference")
        expect(headline, toContain: "your session best", settled: true)

        // Closed, it opens again from the video.
        let coaching = app.windows["Coaching"]
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(coaching.waitForNonExistence(timeout: Self.timeout))
        menu("Window", projectWindows.firstMatch.title)
        menu("Session", "Coach…")
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "Session ▸ Coach… did not open it from the video")
        expect(headline, toContain: "your session best", settled: true)
        XCTAssertEqual(projectWindows.count, 1, "A second video")
    }

    /// #760: Coach… and Compare With, asked for while the walk was left on a corner page, start
    /// the walk again at The Lap; on the Data view the session asked for is ticked and drawn.
    @MainActor
    func testCoachAndCompareWithStartTheWalkAtTheLap() throws {
        selectTheCoachingSession(visits: 2)
        let coach = app.buttons["logbook.coach"]
        XCTAssertTrue(coach.isReady(within: Self.timeout), "No Coach… in the detail")
        coach.click()
        let step = app.staticTexts["coaching.walkthrough.step"]
        let next = app.buttons["coaching.walkthrough.next"]
        XCTAssertTrue(step.isThere(within: Self.timeout * 2), "The window did not open on the walkthrough")
        expect(step, toRead: "The Lap", settled: true)
        try leaveTheWalkOnACorner()

        // Coach… again, for the same lap and the same reference: back to the start.
        menu("Window", "Logbook")
        XCTAssertTrue(coach.waitForExistence(timeout: Self.timeout))
        coach.click()
        expect(step, toRead: "The Lap", settled: true)
        XCTAssertTrue(next.waitForExistence(timeout: Self.timeout))
        try leaveTheWalkOnACorner()

        // Compare With the other visit: a new comparison, from its start.
        menu("Window", "Logbook")
        compareWithTheOtherVisit()
        let headline = app.staticTexts["coaching.walkthrough.headline"]
        XCTAssertTrue(headline.isThere(within: Self.timeout * 2), "Compare With did not open on The Lap")
        expect(step, toRead: "The Lap", settled: true)
        // The other visit's lap is named once (#760): the parenthesis keeps its time alone.
        let words = headline.value as? String ?? headline.label
        XCTAssertFalse(words.range(of: #"lap \d+ \(Lap \d+,"#, options: .regularExpression) != nil, words)

        // On Data, the same choice ticks the other visit's lap beside this session's and draws them.
        let data = app.radioButtons["Data"].exists ? app.radioButtons["Data"] : app.buttons["Data"]
        data.click()
        menu("Window", "Logbook")
        compareWithTheOtherVisit()
        let delta = app.descendants(matching: .any).matching(identifier: "analysis.delta").firstMatch
        XCTAssertTrue(delta.isThere(within: Self.timeout * 2), "No delta-T on the Data view")
        let ticked = app.checkBoxes.matching(
            NSPredicate(format: "identifier BEGINSWITH 'analysis.lap.' AND value == 1"))
        let two = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count >= 2"), object: ticked)
        XCTAssertEqual(XCTWaiter().wait(for: [two], timeout: Self.timeout * 2), .completed, "Two laps are not ticked")
        let sessions = Set(ticked.allElementsBoundByIndex.map { $0.identifier.components(separatedBy: "#")[0] })
        XCTAssertEqual(sessions.count, 2, "The other visit's lap is not ticked: \(sessions)")
    }

    /// Next until a corner page shows, the walk then left there.
    @MainActor
    private func leaveTheWalkOnACorner() throws {
        let next = app.buttons["coaching.walkthrough.next"]
        let step = app.staticTexts["coaching.walkthrough.step"]
        // The best lap against itself has no corner to go through: the slow lap has two.
        app.buttons["coaching.walkthrough.change"].click()
        let lapPicker = app.popUpButtons["coaching.lap"]
        XCTAssertTrue(lapPicker.isThere(within: Self.timeout), "No lap to choose under Change…")
        choosePopUpItem("Lap 2 — 0:44.60", in: lapPicker)
        app.typeKey(.escape, modifierFlags: [])
        expect(app.staticTexts["coaching.walkthrough.headline"], toContain: "Lap 2")
        expect(step, toRead: "The Lap", settled: true)
        next.click()
        XCTAssertTrue(app.staticTexts["coaching.walkthrough.corner"].isThere(within: Self.timeout))
        expect(step, toContain: "1 of")
        // The fixture's circuit is not one that is known, so nothing is said of its road (#918).
        XCTAssertTrue(
            app.descendants(matching: .any)["coaching.lines"].firstMatch.waitForExistence(timeout: Self.timeout),
            "The corner has no picture")
        XCTAssertFalse(app.staticTexts["coaching.lines.road"].exists, "A road at a circuit nobody knows")
    }

    @MainActor
    private func compareWithTheOtherVisit() {
        let compare = app.menuButtons["logbook.compareWith"]
        XCTAssertTrue(compare.isReady(within: Self.timeout), "No Compare With")
        compare.click()
        let choice = compare.menus.menuItems.firstMatch
        XCTAssertTrue(choice.isReady(within: Self.timeout), "Nothing to compare with")
        choice.click()
    }

    /// The Logbook at launch, a day added, and the coaching fixture's session selected; with two
    /// visits, a second visit to its circuit too, and the first of the two selected.
    @MainActor
    func selectTheCoachingSession(visits: Int = 1) {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        if visits > 1 {
            testing("Add Fixture Second Visit")
            XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Track Day sheet")
            XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
            done.click()
        }

        // Found by its file name.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.isReady(within: Self.timeout))
        search.click()
        search.typeText("coaching-laps")
        let rows = sessionRows
        let narrowed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "count == %d", visits), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [narrowed], timeout: Self.timeout), .completed, "Search did not narrow")
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
    }

    @MainActor
    func pressCoach() {
        let coach = app.buttons["logbook.coach"]
        XCTAssertTrue(coach.isReady(within: Self.timeout), "No Coach… in the detail")
        coach.click()
        showAllCorners()
    }

    /// New Video in the session's detail, waited for until its data file is in.
    @MainActor
    private func newProjectFromTheSession() {
        XCTAssertTrue(sessionNewProject.isReady(within: Self.timeout), "No New Video in the detail")
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.isThere(within: Self.timeout), "No new project")
        XCTAssertTrue(sidebarInput("coaching-laps").waitForExistence(timeout: Self.timeout * 2), "No data input")
    }
}
