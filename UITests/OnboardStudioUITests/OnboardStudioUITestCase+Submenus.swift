import XCTest

extension OnboardStudioUITestCase {
    /// Clicks `item` inside the `submenu` of the top-level `menu`.
    func menu(_ menu: String, _ submenu: String, _ item: String) {
        let bar = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(bar.isThere(within: Self.timeout), "No \(menu) menu")
        bar.click()
        let sub = bar.menus.menuItems[submenu]
        XCTAssertTrue(sub.isReady(within: Self.timeout), "No \(menu) ▸ \(submenu)")
        choose(item, in: sub, "\(menu) ▸ \(submenu)")
    }

    /// Clicks `item` in the Testing menu, at its top or in whichever of its submenus holds it: a test names the row
    /// and not where it is, so rows can move as a menu fills up (#1106). `Scripts/check-testing-menu.sh` keeps every
    /// title there to one row.
    func testing(_ item: String) {
        let bar = app.menuBars.menuBarItems["Testing"]
        XCTAssertTrue(bar.isThere(within: Self.timeout), "No Testing menu")
        bar.click()
        // A submenu's items are in the tree before it opens, so this finds the row wherever it is.
        let row = bar.menus.menuItems[item].firstMatch
        XCTAssertTrue(row.isThere(within: Self.timeout), "No Testing ▸ \(item)")
        let holder = testingSubmenus.containing(NSPredicate(format: "title == %@", item)).firstMatch
        if holder.exists {
            let submenu = holder.title
            choose(item, in: bar.menus.menuItems[submenu], "Testing ▸ \(submenu)")
        } else {
            XCTAssertTrue(row.isReady(within: Self.timeout), "No Testing ▸ \(item)")
            row.click()
        }
    }

    /// The titles in the Testing menu that open a submenu: the items with a menu inside them.
    var testingSubmenus: XCUIElementQuery {
        app.menuBars.menuBarItems["Testing"].menus.menuItems.containing(.menu, identifier: nil)
    }

    /// Clicks `item` in the submenu of `sub`, whose menu is open.
    private func choose(_ item: String, in sub: XCUIElement, _ submenu: String) {
        let entry = sub.menus.menuItems[item]
        XCTAssertTrue(entry.isThere(within: Self.timeout), "No \(submenu) ▸ \(item)")
        openSubmenu(of: sub, until: entry, submenu)
        followPointer(from: sub, into: sub.menus.firstMatch, to: entry, "\(submenu) ▸ \(item)")
        entry.click()
    }

    /// Opens the submenu of `sub`, until its `entry` can be clicked.
    func openSubmenu(of sub: XCUIElement, until entry: XCUIElement, _ submenu: String) {
        // A submenu's items are in the tree before it opens, so a hover that did not open it left
        // the click on nothing and the menu open (GripUITests on CI, #790). Until the item can be
        // clicked, hover again, then click the submenu's title, which opens it too.
        var tries = 0
        repeatUntil(
            entry, matches: NSPredicate(format: "hittable == true"), attempts: 4, each: 2,
            "\(submenu) did not open"
        ) {
            if tries.isMultiple(of: 2) { sub.hover() } else { sub.click() }
            tries += 1
        }
    }

    /// Takes the pointer from a submenu's title to `entry` the way a person does, and waits for it
    /// at each step. It goes sideways into the open submenu along the title's own row, then up or
    /// down inside it.
    ///
    /// On CI the pointer reaches a point seconds after it is sent there (#884). A straight line
    /// from a title in the Testing menu, whose submenu opens to the left of it, crosses the rows
    /// above the title, and the submenu closed while the pointer was on them. Into Apply Template's
    /// submenu, the click was sent while the pointer was still at its edge. Either way the item's
    /// click chose nothing.
    private func followPointer(from title: XCUIElement, into list: XCUIElement, to entry: XCUIElement, _ what: String) {
        movePointer(onto: title, "the title of \(what)")
        let titleFrame = title.frame
        let listFrame = list.frame
        // Just inside the submenu's near edge, level with the title (or as near as the submenu
        // reaches, when the screen's edge has pushed it up or down).
        let x = listFrame.midX < titleFrame.midX ? listFrame.maxX - 12 : listFrame.minX + 12
        let y = min(max(titleFrame.midY, listFrame.minY + 4), listFrame.maxY - 4)
        let inside = title.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: x - titleFrame.minX, dy: y - titleFrame.midY))
        movePointer(to: inside, into: listFrame, "the submenu of \(what)")
        movePointer(onto: entry, what)
    }
}
