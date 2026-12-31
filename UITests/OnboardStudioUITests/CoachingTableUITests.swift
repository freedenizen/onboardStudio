import XCTest

// ci-shard: 5
/// J33: the corners table of the Coaching window keeps rows in reach with a corner's detail open, so that the next
/// corner can be chosen from it (#1077). Every step is asked, with the sizes, so one run says from which it is too small.
final class CoachingTableUITests: OnboardStudioUITestCase {
    private var coaching: XCUIElement { app.windows["Coaching"] }
    private var table: XCUIElement {
        coaching.descendants(matching: .any).matching(identifier: "coaching.table").firstMatch
    }
    private var detail: XCUIElement {
        coaching.descendants(matching: .any).matching(identifier: "coaching.detail").firstMatch
    }
    /// Each corner's Time Lost, one to a row: the speeds have a sign too, and are not in seconds. One that is not on
    /// show has no size.
    private var rows: XCUIElementQuery {
        table.staticTexts.matching(
            NSPredicate(
                format: "(value BEGINSWITH '+' OR value BEGINSWITH %@) AND value ENDSWITH ' s'", "\u{2212}"))
    }

    /// The least height is that of two rows and the top of a third, and the laps have two corners.
    @MainActor
    private func expectRowsInReach(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(rows.firstMatch.isThere(within: Self.timeout), "\(step): no corners", file: file, line: line)
        var inReach = 0
        let deadline = Date(timeIntervalSinceNow: 3)
        repeat {
            inReach = rows.allElementsBoundByIndex.filter(\.isHittable).count
        } while inReach < 2 && Date() < deadline
        XCTAssertGreaterThanOrEqual(
            inReach, 2,
            "\(step): window \(coaching.frame.size), table \(table.frame.size), rows \(rows.count)",
            file: file, line: line)
    }

    /// All Corners on the slow lap, then the detail of its biggest loss, and that corner marked.
    @MainActor
    private func openACornersDetail(withClip: Bool) {
        continueAfterFailure = true
        launch()
        if withClip { addFixtureVideo() }
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").isThere(within: Self.timeout), "No fixture data")
        menu("Session", "Coach…")
        showAllCorners()
        XCTAssertTrue(app.staticTexts["coaching.headline"].isThere(within: Self.timeout * 2), "Not read")
        expectRowsInReach("opened")
        choosePopUpItem("Lap 2 — 0:44.60", in: app.popUpButtons["coaching.lap"])
        expect(app.staticTexts["coaching.headline"], toContain: "Lap 2 ", settled: true)
        expectRowsInReach("the slow lap")
        app.buttons["coaching.showMe.1"].click()
        let mark = app.popUpButtons["coaching.trafficMark"]
        XCTAssertTrue(mark.isThere(within: Self.timeout), "No detail")
        expectRowsInReach("a corner's detail open")
        choosePopUpItem("Held Up by Traffic", in: mark)
        expect(app.staticTexts["coaching.headline"], toContain: "held up by traffic", settled: true)
        expectRowsInReach("that corner marked")
    }

    /// The clips not yet read for traffic are offered in a bar at the window's foot, which is all on show too.
    @MainActor
    func testRowsStayInReachBesideAVideoWithAClip() throws {
        openACornersDetail(withClip: true)
        let find = coaching.buttons["Find Traffic in Clips"]
        XCTAssertTrue(find.isReady(within: Self.timeout), "No offer to read the clips")
        XCTAssertLessThanOrEqual(find.frame.maxY, coaching.frame.maxY, "The bar is cut off by the window's edge")
    }

    /// The next corner is chosen from the table with the detail open, at the window's default size and at its least, and
    /// what the advice has no room for is a scroll away.
    @MainActor
    func testTheNextCornerIsChosenFromTheTableAtTheWindowsLeastSize() throws {
        openACornersDetail(withClip: false)
        XCTAssertTrue(detail.staticTexts["Turn 1"].exists, "Not the detail of the biggest loss")
        rows.element(boundBy: 1).click()
        XCTAssertTrue(detail.staticTexts["Turn 2"].isThere(within: Self.timeout), "Not the next corner's detail")

        holdAtItsSmallest(coaching)
        expectRowsInReach("the window at its least size")
        let plan = coaching.staticTexts["coaching.plan.needsCircuit"]
        reveal(plan)
        XCTAssertTrue(plan.isHittable, "The advice does not scroll to its end")
    }
}
