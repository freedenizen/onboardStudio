import XCTest

// ci-shard: 1
/// J48: the day's clips are kept with its sessions, assigned by hand when the clocks cannot say,
/// and go into a new project with the data (#394).
final class LogbookClipsUITests: OnboardStudioUITestCase {
    @MainActor
    func testAClipIsAssignedAndANewProjectHasVideoAndData() throws {
        launch()
        menu("Window", "Logbook")
        let newDay = app.buttons["logbook.newTrackDay"]
        XCTAssertTrue(newDay.waitForExistence(timeout: Self.timeout))
        newDay.click()
        let search = app.textFields["trackday.new.circuit"]
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout), "No New Track Day sheet")
        search.click()
        search.typeText("Thunderhill")
        app.descendants(matching: .any).matching(identifier: "trackday.new.useTyped").firstMatch.click()
        app.buttons["trackday.new.create"].click()
        XCTAssertTrue(app.staticTexts["trackday.header.title"].waitForExistence(timeout: Self.timeout))

        // The fixtures onto the day, whatever their dates: the clip has no clock the sessions agree
        // with, so it waits.
        testing("Add Fixture Sessions to Selected Day")
        let summary = finishAddingToDay(.thisDay)
        XCTAssertTrue(summary.contains("clip"), summary)
        let clip = app.popUpButtons["trackday.clip.test-3s.mp4"]
        XCTAssertTrue(clip.waitForExistence(timeout: Self.timeout), "The clip is not listed on the day")
        XCTAssertEqual(clip.value as? String, "Not assigned")

        // Assign it to the RaceChrono session by hand, then the session knows its video.
        clip.click()
        let sessions = clip.menus.menuItems
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 1"), object: sessions)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "No sessions to choose")
        sessions.element(boundBy: 1).click()
        let assigned = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH 'Session'"), object: clip)
        XCTAssertEqual(
            XCTWaiter().wait(for: [assigned], timeout: Self.timeout), .completed, clip.value as? String ?? "")

        // Every session listed is a row; the one with the clip shows it under Video.
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let video = app.descendants(matching: .any).matching(identifier: "logbook.clip.test-3s.mp4").firstMatch
        var found = false
        for index in 0..<min(rows.count, 8) where !found {
            rows.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
            XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout))
            found = video.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(found, "No session lists the clip under Video")

        // New Project: the clip and the data file, laid out.
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.waitForExistence(timeout: Self.timeout), "No new project")
        XCTAssertTrue(
            sidebarInput("test-3s").waitForExistence(timeout: Self.timeout * 2), "The clip is not a video input")
        let data = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'input.'"))
        let both = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count >= 2"), object: data)
        XCTAssertEqual(XCTWaiter().wait(for: [both], timeout: Self.timeout), .completed, "No data input beside it")
        XCTAssertTrue(sidebarObject("Speed").waitForExistence(timeout: Self.timeout), "Classic Dash was not applied")
    }

    /// A day's Clips (#758): a click on the word opens and folds the list, not only its arrow; each
    /// clip's pop-up shows its session whole; open, the list keeps the sessions in view.
    @MainActor
    func testTheClipsHeadingOpensTheListAndTheSessionsStayInView() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        // A day, and the fixtures onto it: its clips wait for their sessions, so the list is open.
        let newDay = app.buttons["logbook.newTrackDay"]
        XCTAssertTrue(newDay.waitForExistence(timeout: Self.timeout))
        newDay.click()
        let search = app.textFields["trackday.new.circuit"]
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout), "No New Track Day sheet")
        search.click()
        search.typeText("Thunderhill")
        app.descendants(matching: .any).matching(identifier: "trackday.new.useTyped").firstMatch.click()
        app.buttons["trackday.new.create"].click()
        XCTAssertTrue(app.staticTexts["trackday.header.title"].waitForExistence(timeout: Self.timeout))
        testing("Add Fixture Sessions to Selected Day")
        finishAddingToDay(.thisDay)
        let window = app.windows["Logbook"].frame
        let heading = app.descendants(matching: .any).matching(identifier: "trackday.header.clips").firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: Self.timeout), "No Clips on the day")

        // The word, not the arrow: the left of the heading past the arrow's width. The heading is
        // one disclosure control, 1 open and 0 folded.
        let word = heading.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: 34, dy: heading.frame.height / 2))
        func isOpen() -> Bool { "\(heading.value ?? "")" == "1" }
        XCTAssertTrue(isOpen(), "The list of clips waiting for a session is folded")
        word.click()
        let folded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !isOpen() }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [folded], timeout: Self.timeout), .completed, "A click on the word did not fold it")
        word.click()
        let opened = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in isOpen() }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [opened], timeout: Self.timeout), .completed, "A click on the word did not open it")

        // Open: each pop-up at its own width, inside the window. (Its value is the whole title
        // however it is drawn: a cut title is for the eye.) Four clips: every row whole, its
        // camera's times under its name, and nothing to scroll.
        let clips = app.popUpButtons.matching(NSPredicate(format: "identifier BEGINSWITH 'trackday.clip.'"))
        XCTAssertTrue(clips.firstMatch.waitForExistence(timeout: Self.timeout), "No clip listed")
        let first = clips.firstMatch.frame
        XCTAssertTrue(app.windows["Logbook"].frame.contains(first), "A clip's pop-up runs out of the window: \(first)")
        let scrolling = app.scrollViews["trackday.header.clipList"]
        XCTAssertFalse(scrolling.exists, "Four clips scroll")
        expectEveryVisibleClipWhole(clips, within: nil)

        // More than the list shows at once: it scrolls, at least two rows tall — not a slot of
        // half a row — and each row in view is whole.
        testing("More Fixtures", "Add Copies of the Day's Clips")
        let more = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 8"), object: clips)
        XCTAssertEqual(XCTWaiter().wait(for: [more], timeout: Self.timeout), .completed, "\(clips.count) clips")
        XCTAssertTrue(scrolling.waitForExistence(timeout: Self.timeout), "Eight clips do not scroll")
        let pitch = clips.element(boundBy: 1).frame.minY - clips.element(boundBy: 0).frame.minY
        XCTAssertGreaterThan(pitch, 0)
        XCTAssertGreaterThanOrEqual(
            scrolling.frame.height, pitch * 2, "The list is \(scrolling.frame.height) tall, a row is \(pitch)")
        XCTAssertLessThan(scrolling.frame.height, pitch * 8, "The list is not bounded")
        expectEveryVisibleClipWhole(clips, within: scrolling.frame)
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No sessions listed")
        // In the window, and a click on it chooses it.
        XCTAssertTrue(
            app.windows["Logbook"].frame.contains(row.frame), "The open list pushed the sessions out of sight")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout), "The session could not be chosen")
        XCTAssertEqual(app.windows["Logbook"].frame, window, "The window changed its size")
    }

    /// Each clip whose pop-up is in view, within `area` when given, has its second line, the
    /// camera's times, under it.
    @MainActor
    private func expectEveryVisibleClipWhole(_ clips: XCUIElementQuery, within area: CGRect?) {
        var seen = 0
        for index in 0..<clips.count {
            let clip = clips.element(boundBy: index)
            if let area, !area.contains(clip.frame) { continue }
            seen += 1
            let times = app.staticTexts["\(clip.identifier).recorded"]
            XCTAssertTrue(times.exists, "No times under \(clip.identifier)")
            if let area { XCTAssertLessThanOrEqual(times.frame.maxY, area.maxY + 1, "\(clip.identifier) is cut") }
        }
        XCTAssertGreaterThanOrEqual(seen, area == nil ? 4 : 2, "Only \(seen) clips in view")
    }
}
