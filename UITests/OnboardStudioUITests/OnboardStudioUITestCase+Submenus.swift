import XCTest

extension OnboardStudioUITestCase {
    /// Clicks `item` inside the `submenu` of the top-level `menu`.
    func menu(_ menu: String, _ submenu: String, _ item: String) {
        let bar = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(bar.waitForExistence(timeout: Self.timeout), "No \(menu) menu")
        bar.click()
        let sub = bar.menus.menuItems[submenu]
        XCTAssertTrue(sub.waitForExistence(timeout: Self.timeout), "No \(menu) ▸ \(submenu)")
        let entry = sub.menus.menuItems[item]
        XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No \(menu) ▸ \(submenu) ▸ \(item)")
        // A submenu's items are in the tree before it opens, so a hover that did not open it left
        // the click on nothing and the menu open (GripUITests on CI, #790). Until the item can be
        // clicked, hover again, then click the submenu's title, which opens it too.
        var tries = 0
        repeatUntil(
            entry, matches: NSPredicate(format: "hittable == true"), attempts: 4, each: 2,
            "\(menu) ▸ \(submenu) did not open"
        ) {
            if tries.isMultiple(of: 2) { sub.hover() } else { sub.click() }
            tries += 1
        }
        entry.click()
    }
}
