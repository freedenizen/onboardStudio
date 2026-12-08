import XCTest

// ci-shard: 4
/// J61 and J62: what comes next, in a new project and in the Logbook (#451, #452). A project with
/// a file in it says its next step above the preview; the Logbook, where the app opens, has a
/// checklist of its own and a tour.
final class GettingStartedUITests: OnboardStudioUITestCase {
    private var nextStep: XCUIElement { app.staticTexts["nextStep.title"] }

    /// J61: a video in a new project, and the bar says the data comes next, with the button that
    /// adds it; Show All Steps puts the checklist in view; Hide takes both away, and Help ▸ Show
    /// Getting Started brings them back.
    @MainActor
    func testANewProjectSaysWhatComesNext() throws {
        launch()
        XCTAssertFalse(nextStep.exists, "An empty project has the welcome, not the bar")
        testing("Add Fixture Video")
        XCTAssertTrue(nextStep.waitForExistence(timeout: Self.timeout * 2), "No next step above the preview")
        expect(nextStep, toRead: "Next step: Add the data")
        XCTAssertEqual(app.buttons["nextStep.action"].label, "Add Data File…")

        app.buttons["nextStep.showAll"].click()
        let checklist = app.staticTexts["Getting Started"]
        XCTAssertTrue(checklist.waitForExistence(timeout: Self.timeout), "Show All Steps did not show the checklist")
        XCTAssertTrue(checklist.isHittable, "The checklist is not in view")

        app.buttons["nextStep.hide"].click()
        XCTAssertTrue(nextStep.waitForNonExistence(timeout: Self.timeout), "Hide left the bar")
        XCTAssertFalse(checklist.exists, "Hide left the checklist")
        menu("Help", "Show Getting Started")
        XCTAssertTrue(nextStep.waitForExistence(timeout: Self.timeout), "Show Getting Started did not bring it back")
    }

    /// J61: a video exported from a project leaves Export done, and the project keeps it: saved and
    /// opened again, it no longer offers the export as the next step (#793).
    @MainActor
    func testAnExportedProjectStaysExported() throws {
        launch()
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        XCTAssertTrue(nextStep.waitForExistence(timeout: Self.timeout * 2), "No next step above the preview")
        expect(nextStep, toRead: "Next step: Export")

        let before = Date()
        // The fixture's window: the empty project the test launched on has an Export button too.
        window.buttons["toolbar.export"].click()
        XCTAssertTrue(app.buttons["export.start"].waitForExistence(timeout: Self.timeout), "No Export sheet")
        app.buttons["export.start"].click()
        XCTAssertTrue(app.buttons["export.reveal"].waitForExistence(timeout: 90), "The export did not finish")
        if let file = JourneyUITests.newestExport(since: before, extension: "mp4") {
            try? FileManager.default.removeItem(at: file)
        }
        app.buttons["export.close"].click()
        XCTAssertTrue(nextStep.waitForNonExistence(timeout: Self.timeout), "Export is still the next step")

        // The export is no step in Undo: it cannot be taken back.
        XCTAssertFalse(undoRedoTitles().undo.contains("Export Video"), "Undo offers to take back the export")
        app.typeKey("s", modifierFlags: .command)
        sleep(1)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Closed without a save prompt")
        testing("Open Fixture Project")
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "The project did not open again")
        XCTAssertTrue(sidebarObject("Speed").waitForExistence(timeout: Self.timeout), "The project did not load")
        XCTAssertFalse(
            nextStep.waitForExistence(timeout: Self.timeout / 2), "Reopened, the project asks for the export again")
    }

    /// J62: the Logbook's checklist, in the detail column while no session is chosen, ticks as the
    /// logbook fills and its buttons lead on; Help ▸ Take the Tour runs the Logbook's own tour.
    @MainActor
    func testTheLogbookHasAChecklistAndATour() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        let title = app.staticTexts["logbook.gettingStarted.title"]
        XCTAssertTrue(title.waitForExistence(timeout: Self.timeout), "No Getting Started in the Logbook")
        let first = app.descendants(matching: .any).matching(identifier: "logbook.gettingStarted.check.1").firstMatch
        expect(first, toRead: "To Do")
        XCTAssertFalse(app.buttons["logbook.gettingStarted.action.2"].isEnabled, "Show the Day with no day")

        testing("Add Fixture Track Day")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        app.buttons["trackday.done"].click()
        expect(first, toRead: "Done")
        // The fixtures come with no car: Show the Day goes to a day whose header has the field.
        app.buttons["logbook.gettingStarted.action.2"].click()
        XCTAssertTrue(
            app.textFields["trackday.header.car"].waitForExistence(timeout: Self.timeout),
            "Show the Day did not show a day")

        menu("Help", "Take the Tour")
        let step = app.staticTexts["tour.step"]
        XCTAssertTrue(step.waitForExistence(timeout: Self.timeout), "No tour in the Logbook")
        expect(step, toRead: "1 of 3")
        XCTAssertTrue(app.staticTexts["Days, circuits and cars"].exists, "Not the Logbook's tour")
        app.buttons["tour.next"].click()
        app.buttons["tour.next"].click()
        expect(step, toRead: "3 of 3")
        app.buttons["tour.next"].click()
        XCTAssertTrue(step.waitForNonExistence(timeout: Self.timeout))

        app.staticTexts["logbook.scope.all"].click()
        XCTAssertTrue(title.waitForExistence(timeout: Self.timeout), "The checklist did not come back")
        app.buttons["logbook.gettingStarted.hide"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: Self.timeout), "Hide left the checklist")
        XCTAssertTrue(app.staticTexts["No Session Selected"].exists)
        menu("Help", "Show Getting Started")
        XCTAssertTrue(title.waitForExistence(timeout: Self.timeout), "Show Getting Started did not bring it back")
    }

    /// J62: the Logbook's tour at first launch, with the checklist showing. The first card is
    /// about the sidebar and sits just beside it, as the other two sit beside what they describe,
    /// off the Getting Started list and off the middle's buttons it names (#761): it used to be
    /// on the far side of the window, on the list. The second is off them too: at the foot of the
    /// sidebar it hid New Track Day… at the Logbook's first size, 1,000 × 620 (#806). The same in
    /// the narrowest window, which is what CI's 1,024-point screen gives.
    @MainActor
    func testTheTourStartsBesideTheSidebar() throws {
        launch(tourSeen: false, logbook: true)
        let window = app.windows["Logbook"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        let step = app.staticTexts["tour.step"]
        XCTAssertTrue(step.waitForExistence(timeout: Self.timeout), "No tour at first launch")
        expect(step, toRead: "1 of 3")
        XCTAssertTrue(
            app.staticTexts["logbook.gettingStarted.title"].waitForExistence(timeout: Self.timeout),
            "No Getting Started beside the tour")

        try expectTheFirstCardBesideTheSidebar("at first launch")
        let saved = window.frame.size
        addTeardownBlock { [self] in MainActor.assumeIsolated { resize(window, to: saved) } }
        resize(window, to: CGSize(width: 1000, height: 620))
        let wide = window.frame.width
        try expectTheFirstCardBesideTheSidebar("at the first size")
        widen(window, by: -900)
        try expectTheFirstCardBesideTheSidebar("in the narrowest window")

        app.buttons["tour.next"].click()
        expect(step, toRead: "2 of 3")
        try expectTheSecondCardOffTheChecklist("on the second card, in the narrowest window")
        widen(window, by: wide - window.frame.width)
        try expectTheSecondCardOffTheChecklist("on the second card, at the first size")

        // The last card has Done alone: Skip did the same there (#793).
        app.buttons["tour.next"].click()
        expect(step, toRead: "3 of 3")
        XCTAssertFalse(app.buttons["tour.skip"].exists, "Skip beside Done on the last card")
        XCTAssertEqual(app.buttons["tour.next"].label, "Done")
        app.buttons["tour.next"].click()
        XCTAssertTrue(step.waitForNonExistence(timeout: Self.timeout), "Done left the tour")

        // Skip, on any card before the last, ends it at once.
        menu("Help", "Take the Tour")
        expect(step, toRead: "1 of 3")
        app.buttons["tour.skip"].click()
        XCTAssertTrue(step.waitForNonExistence(timeout: Self.timeout), "Skip left the tour")
    }

    /// The card on none of the Getting Started list's steps, nor the empty Logbook's buttons: the
    /// second used to sit on the list and hide three of its steps (#793), then at the foot of the
    /// sidebar on New Track Day… (#806).
    @MainActor
    private func expectTheSecondCardOffTheChecklist(_ when: String) throws {
        let card = app.descendants(matching: .any).matching(identifier: "tour.card").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: Self.timeout), "\(when): no tour card")
        var checklist = [app.staticTexts["logbook.gettingStarted.title"], app.buttons["logbook.gettingStarted.hide"]]
        for number in 1...5 {
            checklist.append(
                app.descendants(matching: .any).matching(identifier: "logbook.gettingStarted.check.\(number)")
                    .firstMatch)
        }
        for element in checklist {
            XCTAssertTrue(element.exists, "\(when): \(element) is not in the checklist")
            XCTAssertFalse(
                card.frame.intersects(element.frame),
                "\(when): the card \(card.frame) is on the checklist's \(element.identifier) \(element.frame)")
        }
        expectTheEmptyLogbookButtons(clearOf: card, when)
    }

    /// The empty Logbook's three buttons, New Track Day…, Add Files… and New Project, all in view
    /// beside the card.
    @MainActor
    private func expectTheEmptyLogbookButtons(clearOf card: XCUIElement, _ when: String) {
        for id in ["logbook.empty.newTrackDay", "logbook.empty.addFiles", "logbook.empty.newProject"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists, "\(when): no \(id) in the empty Logbook")
            XCTAssertFalse(
                card.frame.intersects(button.frame), "\(when): the card \(card.frame) is on \(id) \(button.frame)")
        }
    }

    @MainActor
    private func expectTheFirstCardBesideTheSidebar(_ when: String) throws {
        let card = app.descendants(matching: .any).matching(identifier: "tour.card").firstMatch
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: Self.timeout), "\(when): no tour card")
        XCTAssertTrue(sidebar.exists, "\(when): no sidebar")
        let checklist = [
            app.staticTexts["logbook.gettingStarted.title"], app.buttons["logbook.gettingStarted.hide"],
            app.buttons["logbook.gettingStarted.action.1"],
        ]
        let gap = card.frame.minX - sidebar.frame.maxX
        XCTAssertGreaterThanOrEqual(gap, 0, "\(when): the card \(card.frame) is on the sidebar \(sidebar.frame)")
        XCTAssertLessThan(gap, 40, "\(when): the card \(card.frame) is not beside the sidebar \(sidebar.frame)")
        XCTAssertGreaterThan(
            card.frame.maxY, sidebar.frame.minY, "\(when): the card \(card.frame) is above the sidebar")
        for element in checklist {
            XCTAssertTrue(element.exists, "\(when): \(element) is not in the checklist")
            XCTAssertFalse(
                card.frame.intersects(element.frame),
                "\(when): the card \(card.frame) is on the checklist's \(element.identifier) \(element.frame)")
        }
        // The buttons in the middle the card says to press stay in view under it.
        expectTheEmptyLogbookButtons(clearOf: card, when)
    }

    /// Drags the window's bottom-right corner to make it `size`, or as near as its minimum allows.
    @MainActor
    private func resize(_ window: XCUIElement, to size: CGSize) {
        guard window.exists else { return }
        let change = CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height)
        guard abs(change.dx) > 1 || abs(change.dy) > 1 else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(change))
    }

    /// Drags the window's bottom-right corner sideways; it stops at the window's minimum. The frame
    /// is kept in the real preferences, so the test widens it back when it ends (as
    /// `LogbookColumnsUITests` does).
    @MainActor
    private func widen(_ window: XCUIElement, by points: CGFloat) {
        guard abs(points) > 1, window.exists else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: points, dy: 0)))
    }
}
