import XCTest

// ci-shard: 1
/// J77: look at laps as data (#556). Analyse Laps… on a Logbook session lays its best two laps over
/// each other: delta-T, speed, the map and the friction circle, one cursor across them, and a
/// corner to zoom to.
final class LapAnalysisUITests: OnboardStudioUITestCase {
    @MainActor
    func testALogbookSessionsLapsAreLaidOverEachOther() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()

        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No session listed")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        toolbarMenu("logbook.more", "Analyse Laps…")

        let window = app.windows["Analysis"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Analysis window")
        let delta = window.descendants(matching: .any).matching(identifier: "analysis.delta").firstMatch
        XCTAssertTrue(delta.waitForExistence(timeout: Self.timeout * 2), "No delta-T trace")
        for panel in ["analysis.speed", "analysis.map", "analysis.frictionCircle"] {
            XCTAssertTrue(
                window.descendants(matching: .any).matching(identifier: panel).firstMatch.exists, "No \(panel)")
        }
        // The friction circle reads each lap against the car's grip from the logbook (#631).
        let target = window.staticTexts["analysis.gripTarget"]
        XCTAssertTrue(
            target.waitForExistence(timeout: Self.timeout), "The friction circle names no grip to read against")
        XCTAssertTrue(text(of: target).contains("the car's grip"), "Not the car's grip: \(text(of: target))")

        // A corner from the menu zooms every trace to it and puts the cursor on its apex.
        let wholeLap = window.buttons["analysis.wholeLap"]
        XCTAssertFalse(wholeLap.isEnabled, "Zoomed in before asked")
        let corners = window.menuButtons["analysis.corners"]
        corners.click()
        let first = corners.menuItems.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout), "No corners to go to")
        let name = first.title
        first.click()
        XCTAssertTrue(wholeLap.isEnabled, "Not zoomed to the corner")
        let cursor = window.staticTexts["analysis.cursor"]
        XCTAssertTrue(text(of: cursor).contains(name), "The cursor is not at \(name): \(text(of: cursor))")
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = "Analysis zoomed to \(name)"
        shot.lifetime = .keepAlways
        add(shot)
        wholeLap.click()
        XCTAssertFalse(wholeLap.isEnabled, "Whole Lap did not show the whole lap")
    }

    /// The fixture session at a circuit, in an empty logbook, selected.
    @MainActor
    private func selectTheFixtureSession() {
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No session listed")
        rows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
    }

    /// The same laps from Coaching's Data view and from the Logbook's Analysis view (⌘4).
    @MainActor
    func testCoachingAndTheLogbookShowTheLapsAsDataToo() throws {
        launch(logbook: true)
        selectTheFixtureSession()

        app.typeKey("4", modifierFlags: .command)
        let inLogbook = app.windows["Logbook"].descendants(matching: .any).matching(identifier: "analysis.delta")
            .firstMatch
        XCTAssertTrue(inLogbook.waitForExistence(timeout: Self.timeout * 2), "No Analysis view in the Logbook")
        app.typeKey("1", modifierFlags: .command)

        let coach = app.buttons["logbook.coach"]
        XCTAssertTrue(coach.waitForExistence(timeout: Self.timeout), "No Coach… on the session")
        reveal(coach)
        coach.click()
        let coaching = app.windows["Coaching"]
        XCTAssertTrue(coaching.waitForExistence(timeout: Self.timeout), "No Coaching window")
        let data = coaching.radioButtons["Data"].exists ? coaching.radioButtons["Data"] : coaching.buttons["Data"]
        XCTAssertTrue(data.waitForExistence(timeout: Self.timeout), "No Data view in Coaching")
        data.click()
        let inCoaching = coaching.descendants(matching: .any).matching(identifier: "analysis.delta").firstMatch
        XCTAssertTrue(inCoaching.waitForExistence(timeout: Self.timeout * 2), "No delta-T in Coaching's Data view")
        let reference = coaching.staticTexts["Reference"]
        XCTAssertTrue(reference.exists, "No reference lap marked")
    }

    /// The Logbook's Analysis view at the window's first size, a session's detail open beside it:
    /// its middle column is narrower than the lap list and the charts side by side, and the list
    /// was painted over the charts (#837). It goes above them now, and nothing overlaps.
    @MainActor
    func testTheLogbooksAnalysisFitsItsColumn() throws {
        launch(logbook: true)
        selectTheFixtureSession()

        app.typeKey("4", modifierFlags: .command)
        let logbook = app.windows["Logbook"]
        let delta = logbook.descendants(matching: .any).matching(identifier: "analysis.delta").firstMatch
        XCTAssertTrue(delta.waitForExistence(timeout: Self.timeout * 2), "No Analysis view in the Logbook")
        let laps = logbook.descendants(matching: .any).matching(identifier: "analysis.laps").firstMatch
        XCTAssertTrue(laps.waitForExistence(timeout: Self.timeout), "No lap list in the Logbook's Analysis")
        let shot = XCTAttachment(screenshot: logbook.screenshot())
        shot.name = "The Logbook's Analysis"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(laps.frame.isEmpty, "The lap list has no room")
        XCTAssertFalse(
            laps.frame.intersects(delta.frame),
            "The lap list \(laps.frame) is drawn over the delta-T trace \(delta.frame)")
        let corners = logbook.menuButtons["analysis.corners"]
        XCTAssertTrue(corners.exists, "No Go to Corner")
        XCTAssertFalse(laps.frame.intersects(corners.frame), "The lap list \(laps.frame) covers Go to Corner")
        // Everything inside the window, none of it pushed past the column's edge.
        XCTAssertTrue(logbook.frame.contains(laps.frame), "The lap list \(laps.frame) runs out of the window")
        XCTAssertLessThanOrEqual(delta.frame.maxX, logbook.frame.maxX, "The delta-T trace runs out of the window")
    }

    /// A project's laps with its video: the picture at the cursor, and Play moving the cursor.
    @MainActor
    func testAProjectsLapsShowTheirPicture() throws {
        launch()
        addFixtureVideo()
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").waitForExistence(timeout: Self.timeout), "Data not listed")
        menu("Window", "Analysis")
        let window = app.windows["Analysis"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Analysis window")
        // The player is AppKit's view, which carries no identifier of SwiftUI's; its Play button does.
        let play = window.buttons["analysis.picture.play"]
        XCTAssertTrue(play.waitForExistence(timeout: Self.timeout * 2), "No picture of the lap")
        // The readout starts wherever the pointer last crossed a trace: a window that opens under the
        // pointer has already been read at one place. Play has to take it somewhere else.
        let cursor = window.staticTexts["analysis.cursor"]
        XCTAssertTrue(cursor.waitForExistence(timeout: Self.timeout), "No cursor readout")
        let before = text(of: cursor)
        play.click()
        let moving = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@ AND label != %@", before, before), object: cursor)
        XCTAssertEqual(
            XCTWaiter().wait(for: [moving], timeout: Self.timeout), .completed, "Play did not move the cursor")
        play.click()
    }
}
