import XCTest

extension ProjectUITests {
    /// Every row of the Testing menu can be clicked on the screen the tests run on. `Scripts/check-testing-menu.sh`
    /// keeps each menu to 600 points by counting the rows in the source; this holds the real menus to the same, so a
    /// macOS with taller rows, or a runner with a shorter screen, is found here and not by whichever test wants the
    /// last row (#1106).
    @MainActor
    func testEveryMenuOfTestingFitsTheScreen() throws {
        launch()
        let bar = app.menuBars.menuBarItems["Testing"]
        XCTAssertTrue(bar.isThere(within: Self.timeout), "No Testing menu")
        bar.click()
        let menu = bar.menus.firstMatch
        XCTAssertTrue(lastRow(of: menu).isReady(within: Self.timeout), "The Testing menu did not open")
        expectRoom(in: menu, "Testing")

        let titles = testingSubmenus.allElementsBoundByIndex.map(\.title)
        XCTAssertFalse(titles.isEmpty, "No submenu found in the Testing menu")
        for title in titles {
            let holder = bar.menus.menuItems[title]
            let submenu = holder.menus.firstMatch
            openSubmenu(of: holder, until: lastRow(of: submenu), "Testing ▸ \(title)")
            expectRoom(in: submenu, "Testing ▸ \(title)")
        }
        // The submenu, then the menu: neither is left open for the test after this one.
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    private func lastRow(of menu: XCUIElement) -> XCUIElement {
        let rows = menu.children(matching: .menuItem)
        return rows.element(boundBy: max(0, rows.count - 1))
    }

    /// An open menu shows its last row whole and is no taller than the script allows.
    private func expectRoom(in menu: XCUIElement, _ name: String) {
        let last = lastRow(of: menu)
        let row = last.frame
        let frame = menu.frame
        XCTAssertTrue(last.isHittable, "\(name)'s last row, \(last.title), cannot be clicked: \(row) in \(frame)")
        XCTAssertTrue(frame.contains(row), "\(name)'s last row, \(last.title), is cut off: \(row) in \(frame)")
        XCTAssertLessThanOrEqual(frame.height, 600, "\(name) is taller than check-testing-menu.sh allows")
    }
}
