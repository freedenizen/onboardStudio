import XCTest

// ci-shard: 5
/// J89: draw the Track Map as a road at its real width (#918). The switch says why it cannot be used where the
/// circuit's edges are not measured. A video that has its laps from the Logbook takes the edges changed there (#934);
/// one that an earlier version saved keeps its own, and is offered them.
final class TrackMapRoadUITests: OnboardStudioUITestCase {
    @MainActor private var road: XCUIElement { app.switches["trackMap.road"] }
    @MainActor private var note: XCUIElement { app.staticTexts["trackMap.roadNote"] }
    @MainActor private var offer: XCUIElement { app.staticTexts["trackMap.circuitEdgesNote"] }

    @MainActor
    func testWithNoCircuitTheSwitchSaysWhyItIsOff() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Track Map")
        XCTAssertTrue(road.waitForExistence(timeout: Self.timeout), "No Road section in the map's inspector")
        XCTAssertFalse(road.isEnabled, "A road can be asked for with no edges to draw it between")
        XCTAssertEqual(road.value as? Int, 0, "The road is on by default")
        expect(note, toContain: "no circuit is set for this data file")
        XCTAssertFalse(offer.exists, "Edges are offered with no circuit")
    }

    @MainActor
    func testTheRoadIsSwitchedOnAndFollowsTheCircuitsEdges() throws {
        makeAProjectAtThunderhill()
        toolbarMenu("toolbar.addObject", "Track Map")
        XCTAssertTrue(road.waitForExistence(timeout: Self.timeout), "No Road section in the map's inspector")
        XCTAssertTrue(road.isEnabled, "The project did not take the circuit's edges: \(text(of: note))")
        expect(note, toContain: "The tarmac between the circuit's measured edges")
        XCTAssertFalse(offer.exists, "The edges the project has just copied are offered again")
        XCTAssertEqual(road.value as? Int, 0, "The road is on by default")

        reveal(road)
        road.click()
        expectRoad(on: true)
        menu("Edit", "Undo Change Road")
        expectRoad(on: false)
        menu("Edit", "Redo Change Road")
        expectRoad(on: true)

        // An edge put right in the Logbook is the video's too, with nothing to press.
        let project = projectWindows.firstMatch.title
        moveAnEdgeInTheLogbook()
        menu("Window", project)
        expectStatus(containing: "This video followed the Logbook, where the track's edges changed.")
        XCTAssertFalse(offer.exists, "The edges the video has taken are offered")
        expect(note, toContain: "The tarmac between the circuit's measured edges")
        expectRoad(on: true)
        // It is no step of the video's Undo, whose last is the road's still.
        menu("Edit", "Undo Change Road")
        expectRoad(on: false)
    }

    /// A video that follows no session keeps the edges it was saved with until its driver asks for the circuit's.
    @MainActor
    func testAnEarlierVideoIsOfferedTheCircuitsEdges() throws {
        makeAProjectAtThunderhill()
        toolbarMenu("toolbar.addObject", "Track Map")
        XCTAssertTrue(road.waitForExistence(timeout: Self.timeout), "No Road section in the map's inspector")
        XCTAssertTrue(road.isEnabled, "The project did not take the circuit's edges: \(text(of: note))")
        reveal(road)
        road.click()
        expectRoad(on: true)
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        // The title has the file's extension on a Mac that shows them.
        let earlier = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Earlier Track Day'")).firstMatch
        XCTAssertTrue(earlier.waitForExistence(timeout: Self.timeout * 2), "Not reopened")
        let map = earlier.staticTexts["object.Track Map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: Self.timeout), "The map is not in the reopened video")
        map.click()
        expectRoad(on: true)
        XCTAssertFalse(offer.exists, "The edges the video has are offered")

        let title = earlier.title
        moveAnEdgeInTheLogbook()
        menu("Window", title)
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "The changed edges are not offered")
        expect(offer, toContain: "have changed in the Logbook since this video copied them")
        let use = app.buttons["trackMap.useCircuitEdges"]
        reveal(use)
        use.click()
        XCTAssertTrue(offer.waitForNonExistence(timeout: Self.timeout), "Still offered once they were taken")
        menu("Edit", "Undo Use the Circuit's Edges")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "Undo did not put the project's own edges back")
        expectRoad(on: true)
    }

    /// The fixture session at Thunderhill in the Logbook, its edges measured from the invented photo as in J87,
    /// and a new project from it in front.
    @MainActor
    private func makeAProjectAtThunderhill() {
        launch(logbook: true, extraArguments: ["-fetchAerialPhotos", "YES", "-aerialSince", "1"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.waitForExistence(timeout: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        let edges = app.descendants(matching: .any)["circuit.card.edges"].firstMatch
        XCTAssertTrue(edges.waitForExistence(timeout: Self.timeout * 3), "The edges were not measured by themselves")

        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let row = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue)
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No session at Thunderhill")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout), "No New Video in the detail")
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(projectWindows.firstMatch.waitForExistence(timeout: Self.timeout), "No new project")
        XCTAssertTrue(
            sidebarInput("coaching-laps-at-circuit").waitForExistence(timeout: Self.timeout * 2), "No data input")
    }

    /// Moves one of the circuit's edges out by a quarter of a metre in Track Edges….
    @MainActor
    private func moveAnEdgeInTheLogbook() {
        menu("Window", "Logbook")
        menu("Session", "Track Edges…")
        let count = app.staticTexts["edges.count"]
        XCTAssertTrue(count.waitForExistence(timeout: Self.timeout * 2), "Session ▸ Track Edges… opened no sheet")
        app.buttons["edges.next"].click()
        XCTAssertTrue(
            app.staticTexts["edges.selection"].waitForExistence(timeout: Self.timeout), "Next selected no place")
        app.typeKey(.upArrow, modifierFlags: [])
        expect(count, toRead: "2 stretches to check")
        app.buttons["edges.done"].click()
        XCTAssertTrue(count.waitForNonExistence(timeout: Self.timeout), "Done left the sheet up")
    }

    @MainActor
    private func expectRoad(on isOn: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let state = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %d", isOn ? 1 : 0), object: road)
        XCTAssertEqual(
            XCTWaiter().wait(for: [state], timeout: Self.timeout), .completed, "The road is not \(isOn ? "on" : "off")",
            file: file, line: line)
    }
}
