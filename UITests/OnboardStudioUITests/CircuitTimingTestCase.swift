import XCTest

/// What the journeys of **Start/Finish and Sectors…** at a circuit share (#934): three sessions at one circuit, two of
/// which no logger counted laps in, the circuit's card, and the sheet. It holds no tests.
class CircuitTimingTestCase: OnboardStudioUITestCase {
    var rows: XCUIElementQuery {
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        return table.descendants(matching: .any).matching(rowTypes)
    }

    var timing: XCUIElement { app.staticTexts["logbook.detail.timing"] }
    var card: XCUIElement { app.descendants(matching: .any)["circuit.card.timing"].firstMatch }
    var line: XCUIElement { app.descendants(matching: .any)["startFinish.line"] }
    var outcome: XCUIElement { app.staticTexts["startFinish.outcome"] }
    var others: XCUIElement { app.staticTexts["startFinish.others"] }
    var done: XCUIElement { app.buttons["startFinish.done"] }

    /// The three sessions entered and their circuit chosen, with its card above them.
    @MainActor
    func showTheCircuit() {
        launch(logbook: true, extraArguments: Self.atFirstLogbookSize)
        expectLogbookAtFirstSize()
        testing("More Fixtures", "Add Fixture Day Timed by a Line")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        showTheCard()
    }

    @MainActor
    func chooseInSidebar(_ name: String) {
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let row = sidebar.staticTexts[name]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No \(name) in the sidebar")
        row.click()
    }

    @MainActor
    func showTheCard() {
        chooseInSidebar("Thunderhill Raceway Park")
        XCTAssertTrue(card.waitForExistence(timeout: Self.timeout), "The card says nothing of the line")
    }

    /// The sessions with no card over them, so that all three are in view on CI's screen.
    @MainActor
    func showTheSessions() {
        chooseInSidebar("All Sessions")
        XCTAssertTrue(card.waitForNonExistence(timeout: Self.timeout), "The circuit's card is still there")
        XCTAssertTrue(rows.element(boundBy: 2).waitForExistence(timeout: Self.timeout), "Not three sessions")
    }

    @MainActor
    func choose(_ index: Int) {
        rows.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(timing.waitForExistence(timeout: Self.timeout), "The detail does not say what timed the laps")
    }

    /// Waits until the sessions, one after another, say they are timed as `wanted`, in any order.
    @MainActor
    func expectTimings(
        _ wanted: [String], _ message: String, file: StaticString = #filePath, line number: UInt = #line
    ) {
        showTheSessions()
        let deadline = Date().addingTimeInterval(Self.timeout * 2)
        var shown: [String] = []
        repeat {
            shown = (0..<3).map { index in
                choose(index)
                usleep(300_000)
                return timing.exists ? text(of: timing) : "being read"
            }
        } while shown.sorted() != wanted.sorted() && Date() < deadline
        XCTAssertEqual(shown.sorted(), wanted.sorted(), message, file: file, line: number)
    }

    @MainActor
    func pressDone() {
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: done)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: Self.timeout), .completed, "Done cannot be pressed")
        done.click()
        XCTAssertTrue(outcome.waitForNonExistence(timeout: Self.timeout * 2), "Done left the sheet up")
    }

    // MARK: - A video of one of them

    // A row read as one element is no static text: it is found by its identifier alone.
    var timedBy: XCUIElement { app.descendants(matching: .any)["data.lapsTimedBy"].firstMatch }
    var splitInto: XCUIElement { app.descendants(matching: .any)["data.sectorsSplitInto"].firstMatch }
    /// The way from the video to the sheet on its session.
    var edit: XCUIElement { app.buttons["data.editInLogbook"] }

    /// A new video of the first session that is, or is not, timed by its file, with its data file in the inspector.
    @MainActor
    func makeAVideo(ofOneItsFileTimes: Bool) {
        showTheCircuit()
        showTheSessions()
        let index = (0..<3).first { index in
            choose(index)
            // The detail can still be of the row before.
            usleep(500_000)
            return (text(of: timing) == "The file's laps") == ofOneItsFileTimes
        }
        XCTAssertNotNil(index, "No such session in the fixture day")
        pressSplitButton(sessionNewProject)
        let data = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'input.'")).firstMatch
        XCTAssertTrue(data.waitForExistence(timeout: Self.timeout * 2), "The video has no data file")
        data.click()
        XCTAssertTrue(edit.waitForExistence(timeout: Self.timeout * 2), "No way from the video to the Logbook")
    }
}
