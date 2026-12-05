import XCTest

// ci-shard: 3
/// #464: with nothing chosen a RaceChrono project's speedometer read metres per second, and the
/// Logbook read km/h whatever Settings said. Speed is now in the unit chosen, else the file's own
/// mph or km/h, else the region's.
final class SpeedUnitUITests: OnboardStudioUITestCase {
    /// Settings ▸ Units ▸ Speed is mph: the Logbook's top speed is in mph, not the km/h it was
    /// written in whatever the setting.
    @MainActor
    func testTheLogbookShowsSpeedInTheUnitChosenInSettings() throws {
        launch(logbook: true, extraArguments: ["-speedUnit", "mph"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout))
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()

        // The first session with a top speed to show: not every fixture has a speed channel.
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let rows = table.descendants(matching: .any).matching(rowTypes)
        let listed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 3"), object: rows)
        XCTAssertEqual(XCTWaiter().wait(for: [listed], timeout: Self.timeout), .completed, "No sessions listed")
        let topSpeed = app.staticTexts["logbook.detail.topSpeed"]
        var found = false
        for index in 0..<min(rows.count, 10) where !found {
            rows.element(boundBy: index).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
            XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout))
            found = topSpeed.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(found, "No session shows a top speed")
        XCTAssertTrue(text(of: topSpeed).hasSuffix(" mph"), text(of: topSpeed))
    }

    /// #651: with the speed in mph a session's air was still in °C, and a season's distance in
    /// kilometres, because there was no setting for either. Each is in the unit chosen.
    @MainActor
    func testTheAirAndTheSeasonsDistanceAreInTheUnitsChosen() throws {
        launch(logbook: true, extraArguments: ["-temperatureUnit", "F", "-distanceUnit", "mi"])
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout))
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No report")
        app.buttons["trackday.done"].click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()

        // The air is typed in Fahrenheit, and read back as it was typed.
        let unit = app.staticTexts["logbook.temperature.unit"]
        XCTAssertTrue(unit.waitForExistence(timeout: Self.timeout), "No air temperature field")
        expect(unit, toRead: "°F")
        let air = app.textFields["logbook.temperature"]
        reveal(air)
        air.click()
        air.typeKey("a", modifierFlags: .command)
        air.typeText("75\n")
        expect(air, toRead: "75")
        // The table's Conditions column says it in the same unit.
        XCTAssertTrue(app.staticTexts["75 °F"].waitForExistence(timeout: Self.timeout), "The table does not say 75 °F")

        // The Season's distance is in miles.
        app.typeKey("3", modifierFlags: .command)
        let season = app.staticTexts["logbook.season.summary"]
        XCTAssertTrue(season.waitForExistence(timeout: Self.timeout), "No Season summary")
        XCTAssertTrue(text(of: season).contains(" mi driven"), text(of: season))
    }

    /// A file that records metres per second, in a region whose roads are signed in kilometres:
    /// a new speedometer reads km/h, and its inspector says where that came from.
    @MainActor
    func testASpeedometerOnMetresPerSecondDataReadsTheRegionsUnit() throws {
        launch(extraArguments: [
            "-speedUnit", "automatic", "-AppleLocale", "de_DE", "-AppleMeasurementUnits", "Centimeters",
            "-AppleMetricUnits", "YES",
        ])
        testing("Add Fixture Data (RaceChrono)")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Data not listed")
        toolbarMenu("toolbar.addObject", "Speedometer")
        XCTAssertTrue(sidebarObject("Speedometer").waitForExistence(timeout: Self.timeout))
        let resolved = app.staticTexts["object.speedUnitResolved"]
        XCTAssertTrue(resolved.waitForExistence(timeout: Self.timeout), "The picker does not say what Automatic is")
        expect(resolved, toRead: "Showing km/h for your region, as the data is in m/s.")

        // The dial is one for kilometres per hour (#487). The fixture reaches about 112 km/h, so
        // it runs to 130 in tens; it was 0–160 whatever the unit, which is a dial in miles per hour.
        let maximum = app.textFields["gauge.maximum"]
        XCTAssertTrue(maximum.waitForExistence(timeout: Self.timeout), "No Maximum field for the gauge")
        reveal(maximum)
        XCTAssertEqual(maximum.value as? String, "130", "The dial was not fitted to the unit it shows")

        // Synchronize reads speed as the dial beside it shows it, and follows it when it changes
        // (#792); it read mph whatever the dial said. Synchronizing needs a video.
        addFixtureVideo()
        app.buttons["toolbar.sync"].click()
        let speed = app.staticTexts["sync.readout.Speed"]
        XCTAssertTrue(speed.waitForExistence(timeout: Self.timeout), "No speed in the sync panel")
        expect(speed, endsWith: " km/h")
        sidebarObject("Speedometer").click()
        choose("mph", inPopUpShowing: "Automatic")
        expect(speed, endsWith: " mph")
    }

    private func expect(_ element: XCUIElement, endsWith suffix: String) {
        let ends = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value ENDSWITH %@", suffix), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [ends], timeout: Self.timeout), .completed, text(of: element))
    }
}
