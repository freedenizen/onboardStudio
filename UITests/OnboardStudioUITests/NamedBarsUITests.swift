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
}
