import XCTest

// ci-shard: 2
/// J47: a track day begins in the logbook — the date, the circuit, the car — and its sessions
/// are added under it (#393).
final class TrackDayCreateUITests: OnboardStudioUITestCase {
    @MainActor
    func testADayIsBegunAndItsSessionsAddedUnderIt() throws {
        launch()
        menu("Window", "Logbook")
        let newDay = app.buttons["logbook.newTrackDay"]
        XCTAssertTrue(newDay.isReady(within: Self.timeout), "No New Track Day… in the toolbar")
        newDay.click()

        // The sheet: a circuit from the catalogue, a car typed, Create.
        let search = app.textFields["trackday.new.circuit"]
        XCTAssertTrue(search.waitForExistence(timeout: Self.timeout), "No New Track Day sheet")
        // Each row is named once: the hint is inside the field, not a second label beside the
        // row's own (#457: "Car · What you drove", "Circuit · Search circuits").
        XCTAssertFalse(app.staticTexts["Search circuits"].exists, "The circuit row has a second label")
        XCTAssertFalse(app.staticTexts["What you drove"].exists, "The car row has a second label")
        XCTAssertEqual(search.placeholderValue, "Search circuits")
        XCTAssertEqual(app.textFields["trackday.new.car"].placeholderValue, "What you drove")
        expect(search, isNamedOnce: "Circuit")
        expect(app.textFields["trackday.new.car"], isNamedOnce: "Car")
        search.click()
        search.typeText("Sonoma")
        // Link-style buttons read as links, so the match is found by identifier alone.
        let match = app.descendants(matching: .any).matching(identifier: "trackday.new.match.Sonoma Raceway").firstMatch
        XCTAssertTrue(match.isReady(within: Self.timeout), "The catalogue did not offer Sonoma")
        match.click()
        XCTAssertTrue(app.staticTexts["trackday.new.circuit.chosen"].waitForExistence(timeout: Self.timeout))
        let car = app.textFields["trackday.new.car"]
        car.click()
        car.typeText("Miata")
        app.buttons["trackday.new.create"].click()

        // The day is chosen in the sidebar and shown above an empty table.
        let title = app.staticTexts["trackday.header.title"]
        XCTAssertTrue(title.isThere(within: Self.timeout), "No day header")
        expect(title, toRead: "Sonoma Raceway", settled: true)
        XCTAssertTrue(app.staticTexts["trackday.header.empty"].exists, "An empty day says so")
        XCTAssertEqual(app.textFields["trackday.header.car"].value as? String, "Miata")
        XCTAssertTrue(app.staticTexts["logbook.day.\(dayLabel(for: "Sonoma Raceway"))"].exists, "Not in the sidebar")

        // Sessions under it: the fixtures, through the hook that stands in for the open panel.
        // Most are dated some other day, so the sheet asks before it files those (#456); a logger
        // with a wrong clock is why the day chosen may still be the answer.
        testing("Add Fixture Sessions to Selected Day")
        let question = app.staticTexts["trackday.strays.question"]
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 3), "No question about the other days' files")
        XCTAssertTrue(text(of: question).contains("not from \(dayLabel(for: "Sonoma Raceway"))"), text(of: question))
        XCTAssertFalse(app.staticTexts["trackday.summary"].exists, "Summed up before the answer")
        let summary = finishAddingToDay(.thisDay)
        XCTAssertFalse(summary.contains("own day"), summary)
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 8"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "No sessions under the day")
        XCTAssertFalse(app.staticTexts["trackday.header.empty"].exists)
        // The sessions took the day's car.
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Miata'")).firstMatch.exists)

        // …and they go on following it (#453): a correction on the day reaches every session that
        // took its car, where it used to change the header and leave them under the old name.
        let sessionCar = app.textFields["logbook.detail.car"]
        XCTAssertTrue(sessionCar.waitForExistence(timeout: Self.timeout), "A session has no Car field")
        XCTAssertEqual(sessionCar.value as? String, "Miata")
        let dayCar = app.textFields["trackday.header.car"]
        dayCar.click()
        dayCar.typeKey("a", modifierFlags: .command)
        dayCar.typeText("MX-5\n")
        expect(sessionCar, toRead: "MX-5", settled: true)
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        XCTAssertTrue(sidebar.staticTexts["MX-5"].waitForExistence(timeout: Self.timeout), "Cars did not follow")
        XCTAssertFalse(sidebar.staticTexts["Miata"].exists, "Sessions were left under the old name")

        // One session was driven in another car: its own field says so, and the day keeps its car.
        sessionCar.click()
        sessionCar.typeKey("a", modifierFlags: .command)
        sessionCar.typeText("GR86\n")
        XCTAssertTrue(sidebar.staticTexts["GR86"].waitForExistence(timeout: Self.timeout), "The session's car was lost")
        XCTAssertEqual(dayCar.value as? String, "MX-5")
        XCTAssertTrue(sidebar.staticTexts["MX-5"].exists, "The other sessions changed car with it")
    }

    /// #456: the files that are not the day's go on the days they say, when that is the answer —
    /// the day chosen keeps only what could be its own, and the logbook gains the other days.
    @MainActor
    func testFilesOfOtherDaysGoOnTheirOwnDaysWhenToldTo() throws {
        launch(logbook: true)
        beginADayAtSonoma()

        testing("Add Fixture Sessions to Selected Day")
        let summary = finishAddingToDay(.ownDays)
        XCTAssertTrue(summary.contains("on their own days"), summary)

        // The day keeps the files with no date and no circuit of their own; the rest are under days
        // of their own. The logbook now spans several years, so the sidebar folds its days under
        // them — and the year of the day being worked on is open, its row still there (#485).
        let onTheDay = rows.count
        XCTAssertGreaterThan(onTheDay, 0, "Nothing stayed on the day")
        let chosen = app.staticTexts["logbook.day.\(dayLabel(for: "Sonoma Raceway"))"]
        XCTAssertTrue(chosen.waitForExistence(timeout: Self.timeout), "The chosen day is folded out of sight")
        // Their rows are here where their year is today's, and folded under years of their own where it is not (#1087).
        XCTAssertTrue(days.count > 1 || years.count > 1, "No days were made for the files of other days")
        app.staticTexts["logbook.scope.all"].click()
        let more = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > %d", onTheDay), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [more], timeout: Self.timeout), .completed, "Only the day's sessions")
    }

    /// #655: with no day chosen, a file dated away from the rest went on a track day of its own
    /// without a word. The sheet asks, as it does for a day chosen first, and the answer for a
    /// clock that was wrong puts the file on the day of the others — Return's answer since #757.
    @MainActor
    func testAFileDatedAwayFromTheRestIsAskedAboutWithNoDayChosen() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout))
        testing("More Fixtures", "Add Fixture Day With One File Dated Apart")
        let question = app.staticTexts["trackday.strays.question"]
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 3), "The sheet did not ask about the file")
        let asked = text(of: question)
        XCTAssertTrue(asked.hasPrefix("1 of these 4 files is not from "), asked)
        let add = app.buttons[StrayAnswer.thisDay.rawValue]
        XCTAssertEqual(add.label.isEmpty ? add.title : add.label, "Add to That Day")
        // #757: the question names its file, and the file's line is first in the list beneath.
        let name = try XCTUnwrap(asked.components(separatedBy: ": ").last?.dropLast().description, asked)
        XCTAssertTrue(name.contains("."), asked)
        let first = app.descendants(matching: .any)["trackday.report"].staticTexts.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout), "No list of the files")
        XCTAssertTrue(text(of: first).hasPrefix(name), "\(text(of: first)) is first, not \(name)")
        expectTrailing(.thisDay)
        // Return gives the answer the sheet recommends for one odd file: Add to That Day.
        app.typeKey(.return, modifierFlags: [])
        let summaryText = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summaryText.waitForExistence(timeout: Self.timeout * 3), "Return did not answer the question")
        let summary = text(of: summaryText)
        app.buttons["trackday.done"].click()
        XCTAssertTrue(summary.hasPrefix("4 sessions added"), summary)
        // One day holds all four: none was made for the file's own date.
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: Self.timeout), "No track day in the sidebar")
        XCTAssertEqual(days.count, 1, "A track day was made for the file dated apart")
    }

    /// #752: with a day chosen, Put on Their Own Days put a file dated unlike the rest on a track
    /// day of its own, and the question about that one file (#655) was never asked. Now it is,
    /// against the day the others went on, and the sheet stops naming the chosen day once nothing
    /// went on it.
    @MainActor
    func testPutOnTheirOwnDaysAsksAboutTheFileDatedApart() throws {
        launch(logbook: true)
        let chosen = dayLabel(for: "Sonoma Raceway")
        beginADayAtSonoma()

        testing("More Fixtures", "Add Fixture Day With One File Dated Apart to Selected Day")
        let question = app.staticTexts["trackday.strays.question"]
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 3), "No question about the files")
        XCTAssertEqual(text(of: question), "None of these 4 files is from \(chosen).")
        XCTAssertTrue(app.staticTexts["Add Sessions to \(chosen)"].exists, "The sheet does not name the chosen day")
        expectTrailing(.ownDays)
        app.buttons[StrayAnswer.ownDays.rawValue].click()

        // The second question: the one file, against the day the other three went on.
        let again = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH '1 of these 4 files is not from '"), object: question)
        XCTAssertEqual(XCTWaiter().wait(for: [again], timeout: Self.timeout * 3), .completed, text(of: question))
        XCTAssertFalse(text(of: question).contains(chosen), text(of: question))
        XCTAssertTrue(app.staticTexts["Add Files to Logbook"].exists, "The sheet still names the chosen day")
        let add = app.buttons[StrayAnswer.thisDay.rawValue]
        XCTAssertEqual(add.label.isEmpty ? add.title : add.label, "Add to That Day")
        expectTrailing(.thisDay)
        add.click()

        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "No summary")
        XCTAssertTrue(text(of: summary).hasPrefix("4 sessions added, on their own days"), text(of: summary))
        XCTAssertTrue(app.staticTexts["Add Files to Logbook"].exists, "The report names a day it has nothing on")
        XCTAssertFalse(app.staticTexts["Add Sessions to \(chosen)"].exists)
        app.buttons["trackday.done"].click()

        // Two days in the sidebar, the chosen one and the others': none for the file's own date. They are of one year
        // or of two, by the year this runs in (#1087).
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: Self.timeout), "No track day in the sidebar")
        openEveryYear()
        XCTAssertEqual(days.count, 2, "A track day was made for the file dated apart")
    }

    /// #485: the days of two years are folded under them, and a year's chevron shows its own. The files' own dates are of
    /// two years, whatever year this runs in, so this is also where `openEveryYear` has a year to open (#1087).
    @MainActor
    func testTheDaysOfTwoYearsAreFoldedUnderThem() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout))
        testing("More Fixtures", "Add Fixture Day With One File Dated Apart")
        let question = app.staticTexts["trackday.strays.question"]
        XCTAssertTrue(question.waitForExistence(timeout: Self.timeout * 3), "The sheet did not ask about the file")
        app.buttons[StrayAnswer.ownDays.rawValue].click()
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No summary")
        app.buttons["trackday.done"].click()

        let two = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 2"), object: years)
        XCTAssertEqual(
            XCTWaiter().wait(for: [two], timeout: Self.timeout), .completed,
            "\(years.count) years in the sidebar, not 2")
        // No day is chosen, so neither year is open.
        XCTAssertEqual(days.count, 0, "A year is open with no day of it chosen")
        openEveryYear()
        XCTAssertEqual(days.count, 2, "A year's day has no row once the year is open")
    }

    /// The question's default answer is its trailing button, as a Mac sheet's default is (#757):
    /// Put on Their Own Days for a day chosen first, Add to That Day for one file dated apart.
    private func expectTrailing(_ answer: StrayAnswer, file: StaticString = #filePath, line: UInt = #line) {
        let buttons = [StrayAnswer.thisDay.rawValue, StrayAnswer.ownDays.rawValue, "trackday.strays.leaveOut"]
            .map { app.buttons[$0] }
        let trailing = buttons.max { $0.frame.maxX < $1.frame.maxX }
        XCTAssertEqual(
            trailing?.identifier, answer.rawValue, "The default answer is not the last button", file: file, line: line)
    }

    /// New Track Day… at Sonoma, which leaves the day chosen in the sidebar.
    private func beginADayAtSonoma() {
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout))
        app.buttons["logbook.newTrackDay"].click()
        let search = app.textFields["trackday.new.circuit"]
        XCTAssertTrue(search.isReady(within: Self.timeout), "No New Track Day sheet")
        search.click()
        search.typeText("Sonoma")
        let match = app.descendants(matching: .any).matching(identifier: "trackday.new.match.Sonoma Raceway").firstMatch
        XCTAssertTrue(match.isReady(within: Self.timeout), "The catalogue did not offer Sonoma")
        match.click()
        app.buttons["trackday.new.create"].click()
        XCTAssertTrue(app.staticTexts["trackday.header.title"].waitForExistence(timeout: Self.timeout))
    }

    /// The sidebar's rows of track days: of the years that are open, once there is more than one.
    private var days: XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'logbook.day.'"))
    }

    /// The years the sidebar folds the track days under, once they are of more than one (#485). Count them or name one:
    /// each is a heading, which a query for static texts lists but its `firstMatch` does not find (#1087).
    private var years: XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'logbook.year.'"))
    }

    /// Unfolds every year of the sidebar, so each day has its row (#485 folds all but the chosen day's).
    ///
    /// The click is beside the year, where the chevron is drawn. A year with a row of its own is open, and is left alone: a
    /// click would fold it.
    private func openEveryYear() {
        for name in (0..<years.count).map({ years.element(boundBy: $0).identifier }) {
            let year = app.staticTexts[name]
            let number = name.replacingOccurrences(of: "logbook.year.", with: "")
            let day = days.matching(NSPredicate(format: "identifier CONTAINS %@", number)).firstMatch
            for inset in [6.0, 10] where !day.exists {
                year.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                    .withOffset(CGVector(dx: -inset, dy: 0)).click()
                _ = day.waitForExistence(timeout: Self.timeout / 2)
            }
            XCTAssertTrue(day.exists, "\(number) did not open: its label is at \(year.frame)")
        }
    }

    /// The rows of the Logbook's table of sessions.
    private var rows: XCUIElementQuery {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes)
    }

    /// "4 Nov 2026 · Sonoma Raceway": today's date, as the sidebar labels a day begun today.
    private func dayLabel(for circuit: String) -> String {
        "\(Date().formatted(date: .abbreviated, time: .omitted)) · \(circuit)"
    }
}
