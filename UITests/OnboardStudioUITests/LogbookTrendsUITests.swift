import XCTest

// ci-shard: 1
/// J44: am I getting quicker, and where — the Logbook's Trends view across visits to a circuit
/// (#353, #332).
final class LogbookTrendsUITests: OnboardStudioUITestCase {
    @MainActor
    func testTrendsReadAcrossTwoVisits() throws {
        launch()
        testing("Add Fixture Second Visit")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout))
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").isThere(within: Self.timeout))
        expectStatus(containing: "in the logbook")
        // A third session cut short after two laps: too few flying laps for a spread (#760).
        testing("More Fixtures", "Add Fixture Short Visit")
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()

        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout), "No Logbook window")
        // The segmented control's segments are radio buttons.
        let trends = app.radioButtons["Trends"].exists ? app.radioButtons["Trends"] : app.buttons["Trends"]
        XCTAssertTrue(trends.isReady(within: Self.timeout), "No Trends view")
        trends.click()
        // One circuit in the logbook, so the trends are of it without choosing: the chart and the corners.
        let chart = app.descendants(matching: .any).matching(identifier: "logbook.trends.chart").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: Self.timeout), "No lap-time chart")
        // Its legend is the view's own, for each name to carry what it means as a help tag (#761).
        for name in ["Best", "Optimal", "Rolling"] {
            let entry = app.descendants(matching: .any).matching(identifier: "logbook.trends.legend.\(name)").firstMatch
            XCTAssertTrue(entry.exists, "No \(name) in the lap-time chart's legend")
        }
        let summary = app.staticTexts["logbook.trends.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout))
        // Both fixture sessions carry no date, so both are the day they were entered (#424).
        XCTAssertTrue((summary.value as? String ?? "").contains("3 timed sessions"), summary.value as? String ?? "")
        // Consistency says why the short session has no bar, and marks its place (#760).
        let missing = app.staticTexts["logbook.trends.consistency.missing"]
        XCTAssertTrue(missing.isThere(within: Self.timeout), "No word for the session without a bar")
        // The percentage as this Mac's region writes it, as the app does.
        let tenPercent = 0.10.formatted(.percent.precision(.fractionLength(0)))
        expect(
            missing,
            toRead: "No bar for 1 session: a session needs three flying laps (within \(tenPercent) of its best).",
            settled: true)
        // Its mark in the chart is named for VoiceOver (and its help tag says the same).
        let mark = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Session ' AND label ENDSWITH ': fewer than three flying laps'")
        ).firstMatch
        XCTAssertTrue(mark.exists, "No mark where the short session's bar would be")
        let corner = app.descendants(matching: .any).matching(identifier: "logbook.trends.corner.1").firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: Self.timeout), "No corner row")
        // One track day: the caption says what the columns measure, not what signs mean (#760).
        let note = app.staticTexts["logbook.trends.corners.note"]
        XCTAssertTrue(note.exists, "No note under the corner table")
        expect(note, toContain: "before the apex where braking began", settled: true)
        XCTAssertFalse((note.value as? String ?? "").contains("other visit"), note.value as? String ?? "")
        let sessions = app.radioButtons["Sessions"].exists ? app.radioButtons["Sessions"] : app.buttons["Sessions"]
        sessions.click()
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout))
    }
}
