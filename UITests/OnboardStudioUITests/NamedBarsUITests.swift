import XCTest

// ci-shard: 4
/// J5, step 6: the throttle and the brake are in Add Object by name (#706).
final class NamedBarsUITests: OnboardStudioUITestCase {
    /// #706: nothing in Add Object said throttle or brake, and Bar had to be guessed. Each is
    /// there by name, and is called by it in the sidebar; the delta bars share a line.
    @MainActor
    func testThrottleAndBrakeBarsAreAddedByName() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Throttle Bar")
        XCTAssertTrue(sidebarObject("Throttle Bar").waitForExistence(timeout: Self.timeout), "No Throttle Bar")
        toolbarMenu("toolbar.addObject", "Brake Bar")
        XCTAssertTrue(sidebarObject("Brake Bar").waitForExistence(timeout: Self.timeout), "No Brake Bar")
        // What Undo will take back is named as the menu named it.
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertTrue(
            app.menuBars.menuBarItems["Edit"].menus.menuItems["Undo Add Brake Bar"].waitForExistence(
                timeout: Self.timeout), "Edit does not say Undo Add Brake Bar")
        app.typeKey(.escape, modifierFlags: [])
        // A variant of one thing is a line inside its submenu.
        toolbarMenu("toolbar.addObject", "Delta Bar", "Time")
        XCTAssertTrue(sidebarObject("Bar").waitForExistence(timeout: Self.timeout), "No delta bar")
    }

    /// #759: a new object lands where it covers nothing. A Throttle Bar and a Brake Bar added one
    /// after the other landed on the tachometer and on each other.
    @MainActor
    func testNewBarsLandClearOfEachOtherAndTheTachometer() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Tachometer")
        toolbarMenu("toolbar.addObject", "Throttle Bar")
        toolbarMenu("toolbar.addObject", "Brake Bar")
        try expectClear(["Tachometer", "Throttle Bar", "Brake Bar"])
    }

    /// #870: a Brake Bar added to the Classic Dash took the nearest free place, across the top of
    /// its tachometer. It goes to a standard place along the frame's edges, clear of every object.
    @MainActor
    func testABrakeBarAddedToTheClassicDashIsClearOfItsTachometer() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        menu("Project", "Apply Template", "Classic Dash")
        XCTAssertTrue(sidebarObject("RPM").waitForExistence(timeout: Self.timeout), "No Classic Dash")
        toolbarMenu("toolbar.addObject", "Brake Bar")
        try expectClear(["Speed", "RPM", "Map", "G", "Lap", "Best", "Gear", "Brake Bar"])
        let rpm = app.buttons["preview.object.RPM"].frame
        let brake = app.buttons["preview.object.Brake Bar"].frame
        XCTAssertTrue(
            brake.maxX <= rpm.minX || brake.minX >= rpm.maxX,
            "The Brake Bar \(brake) stands over the tachometer \(rpm)")
    }

    /// No two of the objects `labels` on the preview share an area.
    @MainActor
    private func expectClear(_ labels: [String]) throws {
        var frames: [String: CGRect] = [:]
        for label in labels {
            let element = app.buttons["preview.object.\(label)"]
            XCTAssertTrue(element.waitForExistence(timeout: Self.timeout), "\(label) is not on the preview")
            frames[label] = element.frame
        }
        for (index, first) in labels.enumerated() {
            for second in labels.dropFirst(index + 1) {
                let a = try XCTUnwrap(frames[first])
                let b = try XCTUnwrap(frames[second])
                // Frames that only touch along an edge share a line, not an area.
                XCTAssertTrue(
                    a.intersection(b).width < 1 || a.intersection(b).height < 1,
                    "\(second) landed on \(first): \(a) and \(b)")
            }
        }
    }
}
