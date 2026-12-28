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
        expect(clip, isNamedOnce: "Session of test-3s.mp4")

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
        var found: Int?
        for index in 0..<min(rows.count, 8) where found == nil {
            rows.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
            XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout))
            if video.waitForExistence(timeout: 1) { found = index }
        }
        let withClip = try XCTUnwrap(found, "No session lists the clip under Clips")
        try expectTheSessionsNumberedAsTheClipsPopUpHasThem(rows, withClip: withClip, clip: clip, in: table)

        // New Video: the clip and the data file, laid out.
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.waitForExistence(timeout: Self.timeout), "No new project")
        XCTAssertTrue(
            sidebarInput("test-3s").waitForExistence(timeout: Self.timeout * 2), "The clip is not a video input")
        let data = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'input.'"))
        let both = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count >= 2"), object: data)
        XCTAssertEqual(XCTWaiter().wait(for: [both], timeout: Self.timeout), .completed, "No data input beside it")
        XCTAssertTrue(sidebarObject("Speed").waitForExistence(timeout: Self.timeout), "Classic Dash was not applied")

        // The clip follows the Logbook, which has the clip with its session (#930).
        sidebarInput("test-3s").click()
        let follows = app.descendants(matching: .any).matching(identifier: "sync.followsLogbook").firstMatch
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout), "The clip does not follow the Logbook")
    }

    /// A day's Clips (#758): a click on the word opens and folds the list, not only its arrow; each
    /// clip's pop-up shows its session whole; open, the list keeps the sessions in view.
    @MainActor
    func testTheClipsHeadingOpensTheListAndTheSessionsStayInView() throws {
        launch(logbook: true)
        let logbook = app.windows["Logbook"]
        XCTAssertTrue(logbook.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        // The Logbook's default size, which fits CI's 1024 × 768 screen (674 points under the menu
        // bar and the Dock): on a larger window the table had room the runner's did not (#758).
        // Window frames are kept in the real preferences, so the size is put back afterwards.
        let original = logbook.frame.size
        resize(logbook, to: CGSize(width: 1000, height: 620))
        addTeardownBlock { [self] in MainActor.assumeIsolated { resize(logbook, to: original) } }
        beginADayWithItsClipsWaiting()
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
        // however it is drawn: a cut title is for the eye.) Each clip in view whole, its camera's
        // times under its name.
        let clips = app.popUpButtons.matching(NSPredicate(format: "identifier BEGINSWITH 'trackday.clip.'"))
        XCTAssertTrue(clips.firstMatch.waitForExistence(timeout: Self.timeout), "No clip listed")
        let first = clips.firstMatch.frame
        XCTAssertTrue(app.windows["Logbook"].frame.contains(first), "A clip's pop-up runs out of the window: \(first)")
        let scrolling = app.scrollViews["trackday.header.clipList"]
        XCTAssertTrue(scrolling.waitForExistence(timeout: Self.timeout), "No list of clips")
        // At this size the list gives way to three sessions in the table: two whole clips at least.
        expectEveryVisibleClipWhole(clips, within: scrolling.frame, atLeast: 2)

        // More than the list shows at once: it scrolls, at least two rows tall — not a slot of
        // half a row — and each row in view is whole.
        testing("More Fixtures", "Add Copies of the Day's Clips")
        let more = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 8"), object: clips)
        XCTAssertEqual(XCTWaiter().wait(for: [more], timeout: Self.timeout), .completed, "\(clips.count) clips")
        let pitch = clips.element(boundBy: 1).frame.minY - clips.element(boundBy: 0).frame.minY
        XCTAssertGreaterThan(pitch, 0)
        XCTAssertGreaterThanOrEqual(
            scrolling.frame.height, pitch * 2, "The list is \(scrolling.frame.height) tall, a row is \(pitch)")
        XCTAssertLessThan(scrolling.frame.height, pitch * 8, "The list is not bounded")
        expectEveryVisibleClipWhole(clips, within: scrolling.frame, atLeast: 2)
        XCTAssertFalse(scrolling.frame.contains(clips.element(boundBy: 7).frame), "Eight clips do not scroll")
        expectThreeSessionsInView(in: logbook)
        XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout), "The session could not be chosen")
        XCTAssertEqual(app.windows["Logbook"].frame, window, "The window changed its size")

        // A shorter window: the list gives the table its three sessions, and keeps two clips.
        resize(logbook, to: CGSize(width: 1000, height: 560))
        expectThreeSessionsInView(in: logbook)
        XCTAssertGreaterThanOrEqual(
            scrolling.frame.height, pitch * 2 - 1, "The list is \(scrolling.frame.height) tall, a row is \(pitch)")
    }

    /// The Session column (#773): each session has its own number, read aloud as "Session N"; the
    /// session the clip went to has the number its pop-up shows; and sorted by the column, the day
    /// reads Session 1, 2, 3… from the top. (A table lists only the rows near its view to
    /// accessibility, so the fixture day's sixteen are not all read.)
    @MainActor
    private func expectTheSessionsNumberedAsTheClipsPopUpHasThem(
        _ rows: XCUIElementQuery, withClip: Int, clip: XCUIElement, in table: XCUIElement
    ) throws {
        func number(_ index: Int) -> String {
            let cell = rows.element(boundBy: index).staticTexts.matching(identifier: "logbook.sessionNumber").firstMatch
            return cell.label.isEmpty ? "\(cell.value ?? "")" : cell.label
        }
        let listed = (0..<min(rows.count, 8)).map(number)
        XCTAssertEqual(Set(listed).count, listed.count, "Two sessions of the day share a number: \(listed)")
        XCTAssertTrue(listed.allSatisfy { $0.hasPrefix("Session ") }, "Not read as Session N: \(listed)")
        let shown = number(withClip)
        XCTAssertTrue(
            (clip.value as? String ?? "").hasPrefix(shown + " ·"),
            "The table says \(shown), the clip's pop-up \(clip.value as? String ?? "")")

        let header = table.buttons.matching(NSPredicate(format: "title == 'Session' OR label == 'Session'")).firstMatch
        XCTAssertTrue(header.exists, "No Session column")
        // A column's heading reads as not hittable, though a click on it sorts.
        header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        let first = (1...min(rows.count, 3)).map { "Session \($0)" }
        let sorted = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (0..<first.count).map(number) == first }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [sorted], timeout: Self.timeout), .completed,
            "Sorted by Session: \((0..<first.count).map(number))")
    }

    /// Each clip whose pop-up is in view within `area`, at least `count` of them, has its second
    /// line, the camera's times, under it.
    @MainActor
    private func expectEveryVisibleClipWhole(_ clips: XCUIElementQuery, within area: CGRect, atLeast count: Int) {
        var seen = 0
        for index in 0..<clips.count {
            let clip = clips.element(boundBy: index)
            if !area.contains(clip.frame) { continue }
            seen += 1
            let times = app.staticTexts["\(clip.identifier).recorded"]
            XCTAssertTrue(times.exists, "No times under \(clip.identifier)")
            XCTAssertLessThanOrEqual(times.frame.maxY, area.maxY + 1, "\(clip.identifier) is cut")
        }
        XCTAssertGreaterThanOrEqual(seen, count, "Only \(seen) clips in view")
    }

    /// A day, and the fixtures onto it: its clips wait for their sessions, so the list is open.
    @MainActor
    private func beginADayWithItsClipsWaiting() {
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
    }

    /// The sessions table under the open list: its first row in the window, three rows in view,
    /// and the third chosen by a click.
    @MainActor
    private func expectThreeSessionsInView(in logbook: XCUIElement) {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let row = rows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No sessions listed")
        // In the window from top to bottom, and a click on it chooses it. Only up and down: a row
        // is as wide as all the table's columns, which at this width run past the window's edge
        // and scroll sideways, so its frame is never inside the window's.
        let inView = table.frame.intersection(logbook.frame)
        func shows(_ frame: CGRect) -> Bool { frame.minY >= inView.minY && frame.maxY <= inView.maxY + 1 }
        XCTAssertTrue(shows(row.frame), "The open list pushed the sessions out of sight: \(row.frame) in \(inView)")
        // Three sessions in view under the open list, the third one chosen by a click.
        XCTAssertGreaterThanOrEqual(rows.count, 3, "The fixture day has fewer than three sessions")
        for index in 0..<3 {
            let frame = rows.element(boundBy: index).frame
            XCTAssertTrue(shows(frame), "Session \(index + 1) is out of sight: \(frame) in \(inView)")
        }
        rows.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
    }

    /// Drags the window's lower right corner until it is `size`.
    @MainActor
    private func resize(_ window: XCUIElement, to size: CGSize) {
        guard window.exists, window.frame.size != size else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(
            forDuration: 0.3,
            thenDragTo: corner.withOffset(
                CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height)))
    }
}
