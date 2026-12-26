import XCTest

// ci-shard: 4
/// J94: place a start/finish line from a session in the Logbook (#934). The line is put where the dot is, moved
/// with the arrow keys and the pointer, each a step of Undo in the sheet, which says what the laps would be; Done
/// times the session by it, and one step of the Logbook's Undo has its file's laps back.
final class StartFinishUITests: OnboardStudioUITestCase {
    private var rows: XCUIElementQuery {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes)
    }

    private var line: XCUIElement { app.descendants(matching: .any)["startFinish.line"] }
    private var outcome: XCUIElement { app.staticTexts["startFinish.outcome"] }
    private var timing: XCUIElement { app.staticTexts["logbook.detail.timing"] }
    private var done: XCUIElement { app.buttons["startFinish.done"] }

    /// What times the session after the first line at Thunderhill: the app ships none there, so it is the circuit's.
    private let byCircuit = "The circuit's line (Thunderhill Raceway Park)"
    private let noLine = "The circuit has no line yet. The first one placed is the circuit's."
    private let unchanged = "This session's laps stay as they are: "

    /// The Logbook at its default size, with the session that has its circuit and its file's laps chosen.
    @MainActor
    private func showTheSession() {
        launch(logbook: true)
        let window = app.windows["Logbook"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        let size = window.frame.size
        addTeardownBlock { @MainActor in self.resize(self.app.windows["Logbook"], to: size) }
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        resize(window, to: CGSize(width: 1000, height: 620))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No sessions")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(timing.waitForExistence(timeout: Self.timeout), "The detail does not say what timed the laps")
        expect(timing, toRead: "The file's laps")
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

    @MainActor
    private func openTheSheet() {
        menu("Session", "Start/Finish and Sectors…")
        XCTAssertTrue(outcome.waitForExistence(timeout: Self.timeout * 2), "The sheet did not read the session")
    }

    /// Waits for the line to say it is somewhere else than `label`, or there again.
    @MainActor
    private func expectLine(
        at label: String, isThere: Bool = true, _ message: String, file: StaticString = #filePath,
        line number: UInt = #line
    ) {
        let there = NSPredicate(format: isThere ? "label == %@" : "label != %@", label)
        let wait = XCTNSPredicateExpectation(predicate: there, object: line)
        XCTAssertEqual(
            XCTWaiter.wait(for: [wait], timeout: Self.timeout), .completed, "\(message): \(line.label)", file: file,
            line: number)
    }

    /// The times in the session's lap table, by lap.
    @MainActor
    private func lapTimes() -> [String] {
        (1...3).map { number in
            let time = app.descendants(matching: .any)["logbook.lap.\(number).time"]
            // "Lap 1 0:41.20": the cell's words are its value, and it has no label.
            return time.waitForExistence(timeout: Self.timeout) ? time.value as? String ?? "" : "no lap \(number)"
        }
    }

    /// Whether each of `times` is one: a table that is gone, or has fewer rows or blank ones, has other times too.
    private func areAllRead(_ times: [String]) -> Bool { times.allSatisfy { $0.contains(":") } }

    /// Waits for the lap table to have `times`, or others, a time in every row either way.
    @MainActor
    private func expectLapTimes(
        _ times: [String], areThere: Bool = true, _ message: String, file: StaticString = #filePath,
        line number: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(Self.timeout)
        var shown = lapTimes()
        while (shown == times) != areThere || !areAllRead(shown), Date() < deadline {
            usleep(200_000)
            shown = lapTimes()
        }
        XCTAssertEqual(shown == times, areThere, "\(message): \(shown)", file: file, line: number)
        XCTAssertTrue(areAllRead(shown), "The lap table does not have its times: \(shown)", file: file, line: number)
    }

    /// Has the dot halfway round the best lap and the line there; its label then.
    @MainActor
    private func placeALine() -> String {
        app.sliders["startFinish.position"].adjust(toNormalizedSliderPosition: 0.5)
        app.buttons["startFinish.placeHere"].click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout), "No line was placed")
        return line.label
    }

    @MainActor
    private func pressDone() {
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: Self.timeout), .completed, "Done cannot be pressed")
        done.click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout * 2), "Done left the sheet up")
    }

    /// Opens a disclosure of a form. Only its chevron does, as for the app's others in a form, and the element is as
    /// wide as the row's inset, the chevron and the word together: a click on its middle lands on the word. Where
    /// the chevron is not at the first of these places, a click there does nothing either.
    @MainActor
    private func open(_ disclosure: XCUIElement) {
        func isOpen() -> Bool { "\(disclosure.value ?? "")" == "1" }
        let leading = disclosure.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        for inset in [26.0, 18, 10] where !isOpen() {
            leading.withOffset(CGVector(dx: inset, dy: 0)).click()
            let deadline = Date().addingTimeInterval(Self.timeout / 2)
            while !isOpen(), Date() < deadline { usleep(200_000) }
        }
        XCTAssertTrue(
            isOpen(), "\(disclosure.label) did not open: \(disclosure.value ?? "no value") at \(disclosure.frame)")
    }

    /// A value typed and not yet entered is what Done keeps: a click on it leaves the keyboard in the field.
    @MainActor
    func testDoneTakesWhatIsTyped() throws {
        showTheSession()
        openTheSheet()
        let placed = placeALine()
        expect(outcome, toContain: "This session: ")
        // The form scrolls for the numbers under Position alone: closed, it is there to be clicked.
        let position = app.sheets.firstMatch.disclosureTriangles.firstMatch
        XCTAssertTrue(position.waitForExistence(timeout: Self.timeout), "No Position")
        let form = app.sheets.firstMatch.scrollViews.containing(.disclosureTriangle, identifier: nil).firstMatch
        XCTAssertTrue(
            form.exists && form.frame.contains(position.frame),
            "Position is outside the form: \(position.frame) in \(form.frame)")
        reveal(position)
        open(position)
        let latitude = app.textFields["startFinish.latitude"]
        XCTAssertTrue(latitude.waitForExistence(timeout: Self.timeout), "No latitude to type")
        reveal(latitude)
        // "Start/finish line, 39.540330, …": two metres north of there.
        let parts = placed.components(separatedBy: ", ")
        let old = try XCTUnwrap(parts.count > 1 ? Double(parts[1]) : nil, "No latitude in \(placed)")
        let typed = String(format: "%.6f", old + 0.00002)
        latitude.click()
        expectKeyboardFocus(in: latitude, "the latitude")
        app.typeKey("a", modifierFlags: .command)
        latitude.typeText(typed)
        pressDone()
        expect(timing, toRead: byCircuit)
        openTheSheet()
        XCTAssertTrue(
            line.label.hasPrefix("Start/finish line, \(typed), "), "Done kept another line than \(typed): \(line.label)"
        )

        // The circuit has a line now, so that one placed over the file's laps is the session's own.
        app.sheets.radioButtons["The File's Laps"].click()
        XCTAssertTrue(line.waitForNonExistence(timeout: Self.timeout), "The file's laps have a line on the map")
        _ = placeALine()
        XCTAssertFalse(app.staticTexts["startFinish.others"].exists, "The session's own line is said to time others")
        pressDone()
        expect(timing, toRead: "A line of its own")
    }

    /// The Analysis window open on the session lists the laps it has now, and those it had after Undo.
    @MainActor
    func testTheAnalysisWindowFollows() throws {
        showTheSession()
        menu("Session", "Analyse Laps…")
        let window = app.windows["Analysis"]
        let laps = window.checkBoxes.matching(NSPredicate(format: "identifier BEGINSWITH 'analysis.lap.'"))
        XCTAssertTrue(laps.firstMatch.waitForExistence(timeout: Self.timeout * 2), "No laps in the Analysis window")
        func listed() -> [String] { laps.allElementsBoundByIndex.map { "\($0.title) \($0.label) \($0.value ?? "")" } }
        func expectListed(_ wanted: [String], areThere: Bool, _ message: String) {
            let deadline = Date().addingTimeInterval(Self.timeout * 2)
            while (listed() == wanted) != areThere, Date() < deadline { usleep(200_000) }
            XCTAssertEqual(listed() == wanted, areThere, "\(message): \(listed())")
        }
        let before = listed()
        menu("Window", "Logbook")
        openTheSheet()
        _ = placeALine()
        expect(outcome, toContain: "This session: ")
        pressDone()
        expectListed(before, areThere: false, "The Analysis window has the laps of before")
        XCTAssertEqual(
            laps.allElementsBoundByIndex.filter { ($0.value as? Int) == 1 }.count, 2, "Not two laps chosen: \(listed())"
        )
        menu("Edit", "Undo Change Start/Finish")
        expect(timing, toRead: "The file's laps")
        expectListed(before, areThere: true, "Undo did not put the Analysis window's laps back")
    }

    @MainActor
    func testALinePlacedForOneSessionTimesItUntilUndone() throws {
        showTheSession()
        let fileLaps = lapTimes()
        XCTAssertTrue(areAllRead(fileLaps), "The lap table does not have its times: \(fileLaps)")
        openTheSheet()
        expect(outcome, toContain: unchanged)
        XCTAssertFalse(line.exists, "The file's laps have a line on the map")
        let words = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", noLine, noLine)
        XCTAssertTrue(
            app.sheets.descendants(matching: .any).matching(words).firstMatch.waitForExistence(timeout: Self.timeout),
            "The sheet does not say whose the first line will be")
        XCTAssertTrue(
            done.isHittable && done.frame.maxY <= app.windows["Logbook"].frame.maxY,
            "Done is off the bottom of a 620-point Logbook: \(done.frame) in \(app.windows["Logbook"].frame)")
        expect(outcome, toContain: "best 0:41.20")

        // Halfway round the best lap, where nothing timed it before.
        let placed = placeALine()
        expect(outcome, toContain: "This session: ")
        XCTAssertTrue(placed.hasPrefix("Start/finish line, "), "The line does not say where it is: \(placed)")

        // The arrow keys move it, ten metres with Shift, and Undo puts it back.
        let middle = line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.click()
        expectLine(at: placed, "A click on the line moved it")
        app.typeKey(.upArrow, modifierFlags: .shift)
        expectLine(at: placed, isThere: false, "The arrow key did not move the line")
        menu("Edit", "Undo Move Start/Finish")
        expectLine(at: placed, "Undo Move Start/Finish did not put the line back")

        // So does a drag of its middle, in one step.
        middle.click(forDuration: 0.2, thenDragTo: middle.withOffset(CGVector(dx: 30, dy: 20)))
        expectLine(at: placed, isThere: false, "Dragging the line did not move it")
        menu("Edit", "Undo Move Start/Finish")
        expectLine(at: placed, "Undo did not put the dragged line back")
        menu("Edit", "Undo Place Start/Finish")
        XCTAssertTrue(line.waitForNonExistence(timeout: Self.timeout), "Undo Place Start/Finish left the line")
        expect(outcome, toContain: unchanged)
        menu("Edit", "Redo Place Start/Finish")
        expectLine(at: placed, "Redo did not place the line again")
        expect(outcome, toContain: "This session: ")

        // Done reads the file by it; what it says is on the session, and its laps are in the table.
        pressDone()
        expect(timing, toRead: byCircuit)
        expectLapTimes(fileLaps, areThere: false, "The lap table has the file's laps")
        openTheSheet()
        expect(outcome, toContain: unchanged)
        expectLine(at: placed, "Reopened, the line is not where it was placed")
        app.buttons["startFinish.cancel"].click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout), "Cancel left the sheet up")

        menu("Edit", "Undo Change Start/Finish")
        expect(timing, toRead: "The file's laps")
        expectLapTimes(fileLaps, "Undo did not put the file's laps back in the table")
    }
}
