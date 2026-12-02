import XCTest

// ci-shard: 3
/// J46: a season on one page — the numbers, the bests, the chart — and out the door as a card (#355).
final class SeasonUITests: OnboardStudioUITestCase {
    @MainActor
    func testTheSeasonPageSumsTheYearAndExportsACard() throws {
        launch()
        testing("Add Fixture Second Visit")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        testing("Add Fixture Data (Coaching Laps)")
        XCTAssertTrue(sidebarInput("coaching-laps").waitForExistence(timeout: Self.timeout))
        expectStatus(containing: "in the logbook")
        let folder = Self.exportDirectory
        let before = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])

        menu("Window", "Logbook")
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: Self.timeout), "No Logbook window")
        let season = app.radioButtons["Season"].exists ? app.radioButtons["Season"] : app.buttons["Season"]
        XCTAssertTrue(season.waitForExistence(timeout: Self.timeout))
        season.click()
        let summary = app.staticTexts["logbook.season.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout), "No season page")
        let text = summary.value as? String ?? ""
        XCTAssertTrue(text.contains("2 sessions"), text)
        app.buttons["logbook.season.card"].click()
        let wrote = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).subtracting(before)
                    .contains { $0.hasSuffix("card.png") }
            }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [wrote], timeout: Self.timeout), .completed, "No card written")
        for name in Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).subtracting(before) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// Every choice in the sidebar has an effect on the Season (#758): a circuit limits it to that
    /// circuit, and its heading says so; a car is its Car pop-up's; All Sessions is the whole year.
    /// The page's pop-ups have their names.
    @MainActor
    func testTheSeasonFollowsTheSidebar() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        let carField = app.textFields["trackday.car"]
        if carField.waitForExistence(timeout: Self.timeout) {
            carField.click()
            carField.typeText("Test Car")
            app.buttons["trackday.car.setButton"].click()
        }
        app.buttons["trackday.done"].click()
        let window = app.windows["Logbook"].frame

        app.typeKey("3", modifierFlags: .command)
        let title = app.staticTexts["logbook.season.title"]
        XCTAssertTrue(title.waitForExistence(timeout: Self.timeout), "No Season page")
        XCTAssertFalse(text(of: title).contains(" at "), text(of: title))
        // Found by their names, as VoiceOver reads them.
        let year = popUp(named: "Year")
        let car = popUp(named: "Car")
        XCTAssertTrue(year.waitForExistence(timeout: Self.timeout), "No pop-up named Year")
        XCTAssertTrue(car.exists, "No pop-up named Car")
        XCTAssertEqual(car.value as? String, "Every car")

        // A circuit in the sidebar: the page is that circuit's, and says so.
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let sonoma = sidebar.staticTexts["Sonoma Raceway"]
        XCTAssertTrue(sonoma.waitForExistence(timeout: Self.timeout), "No Sonoma Raceway in the sidebar")
        sonoma.click()
        expect(title, toContain: " at Sonoma Raceway")
        XCTAssertTrue(app.staticTexts["logbook.season.title"].exists, "The Season gave way to the sessions")

        // A car: the Car pop-up's, and the circuit no longer limits the page.
        sidebar.staticTexts["Test Car"].click()
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Test Car'"), object: car)
        XCTAssertEqual(XCTWaiter().wait(for: [chosen], timeout: Self.timeout), .completed, "\(car.value ?? "")")
        expect(title, toContain: "in the Test Car")
        XCTAssertFalse(text(of: title).contains(" at "), text(of: title))

        // All Sessions: every car, the whole year.
        sidebar.staticTexts["logbook.scope.all"].click()
        let every = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Every car'"), object: car)
        XCTAssertEqual(XCTWaiter().wait(for: [every], timeout: Self.timeout), .completed, "\(car.value ?? "")")
        XCTAssertTrue(text(of: title).hasPrefix("Season "), text(of: title))
        XCTAssertEqual(app.windows["Logbook"].frame, window, "The window changed its size")
    }

    /// The Season's pop-up named `name`: its label on macOS 26, its title on macOS 27.
    @MainActor
    private func popUp(named name: String) -> XCUIElement {
        app.popUpButtons.matching(NSPredicate(format: "label == %@ OR title == %@", name, name)).firstMatch
    }
}
