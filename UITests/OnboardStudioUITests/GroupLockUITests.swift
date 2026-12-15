import XCTest

// ci-shard: 5
/// J20: lock a finished object, and group objects that belong together (#90).
final class GroupLockUITests: OnboardStudioUITestCase {
    /// #893: Edit ▸ Delete, where a Mac user looks first, deletes the object selected, as Project ▸
    /// Delete Selected Object does. It stood dimmed with an object selected.
    @MainActor
    func testEditDeleteDeletesTheSelectedObject() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        let object = sidebarObject("Speedometer")
        XCTAssertTrue(object.waitForExistence(timeout: Self.timeout))
        object.click()
        menu("Edit", "Delete")
        XCTAssertTrue(object.waitForNonExistence(timeout: Self.timeout), "Edit ▸ Delete left the object")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Delete Speedometer")

        // With nothing selected there is nothing for it to take.
        let edit = app.menuBarItems["Edit"]
        edit.click()
        XCTAssertFalse(edit.menus.menuItems["Delete"].isEnabled, "Edit ▸ Delete is on with nothing selected")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// #893: while a text field of the inspector is being typed in, Edit ▸ Delete is the field's,
    /// for its own text: the object it names stays.
    @MainActor
    func testEditDeleteInATextFieldLeavesTheObject() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        let object = sidebarObject("Speedometer")
        XCTAssertTrue(object.waitForExistence(timeout: Self.timeout))
        object.click()
        let label = app.textFields["Label"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: Self.timeout), "No Label field in the inspector")
        label.click()
        expectKeyboardFocus(in: label, "The Label field")
        app.typeKey("a", modifierFlags: .command)
        menu("Edit", "Delete")
        XCTAssertTrue(object.exists, "Edit ▸ Delete in a text field deleted the object")
        XCTAssertNotEqual(undoRedoTitles().undo, "Undo Delete Speedometer", "The delete reached the project")
        // Escape abandons what was done to the label.
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(object.exists)
    }

    @MainActor
    func testGroupLockUngroupDeleteUndo() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        toolbarMenu("toolbar.addObject", "Lap Timer")
        XCTAssertTrue(sidebarObject("Timer").waitForExistence(timeout: Self.timeout))

        // ⌘-click builds a selection, as in the Finder.
        sidebarObject("Speedometer").click()
        XCUIElement.perform(withKeyModifiers: .command) { sidebarObject("Timer").click() }
        XCTAssertTrue(app.staticTexts["2 Objects"].waitForExistence(timeout: Self.timeout), "No multiple selection")

        menu("Project", "Group")
        XCTAssertTrue(app.staticTexts["Group of 2"].waitForExistence(timeout: Self.timeout), "Not grouped")

        // A group locks as a whole, and a lock keeps the delete key off it too.
        menu("Project", "Lock")
        XCTAssertTrue(app.buttons["object.Speedometer.lock"].waitForExistence(timeout: Self.timeout))
        expect(app.buttons["object.Speedometer.lock"], toRead: "Unlock Speedometer")
        expect(app.buttons["object.Timer.lock"], toRead: "Unlock Timer")
        menu("Project", "Delete Selected Object")
        expectStatus(containing: "Locked objects are not deleted")
        XCTAssertTrue(sidebarObject("Speedometer").exists)

        // Unlock and ungroup: still both selected, now as separate objects.
        menu("Project", "Unlock")
        expect(app.buttons["object.Speedometer.lock"], toRead: "Lock Speedometer")
        menu("Project", "Ungroup")
        XCTAssertTrue(
            app.staticTexts["2 Objects"].waitForExistence(timeout: Self.timeout), "Ungroup lost the selection")

        // One delete for both, and one undo brings both back.
        menu("Project", "Delete Selected Object")
        XCTAssertTrue(sidebarObject("Speedometer").waitForNonExistence(timeout: Self.timeout))
        XCTAssertFalse(sidebarObject("Timer").exists)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(sidebarObject("Speedometer").waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(sidebarObject("Timer").exists)
    }

    /// Right-click ▸ Delete on a row deletes that row, even when it is the first of several
    /// selected — not the whole selection.
    @MainActor
    func testDeletingARowFromItsMenuDeletesOnlyThatRow() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        toolbarMenu("toolbar.addObject", "Lap Timer")
        sidebarObject("Speedometer").click()
        XCUIElement.perform(withKeyModifiers: .command) { sidebarObject("Timer").click() }
        XCTAssertTrue(app.staticTexts["2 Objects"].waitForExistence(timeout: Self.timeout))
        sidebarObject("Speedometer").rightClick()
        let delete = app.menuItems.matching(NSPredicate(format: "title == 'Delete'"))
            .allElementsBoundByIndex.first(where: \.isHittable)
        try XCTUnwrap(delete, "No Delete on the row's menu").click()
        XCTAssertTrue(sidebarObject("Speedometer").waitForNonExistence(timeout: Self.timeout))
        XCTAssertTrue(sidebarObject("Timer").exists, "Delete took the rest of the selection with it")
    }

    /// Dragging one member of a group on the preview moves the whole group.
    @MainActor
    func testDraggingAGroupMemberMovesTheGroup() throws {
        launch()
        addFixtureVideo()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        toolbarMenu("toolbar.addObject", "Lap Timer")
        let before = (speedometer: frame(of: "Speedometer"), timer: frame(of: "Timer"))

        sidebarObject("Speedometer").click()
        XCUIElement.perform(withKeyModifiers: .command) { sidebarObject("Timer").click() }
        menu("Project", "Group")
        XCTAssertTrue(app.staticTexts["Group of 2"].waitForExistence(timeout: Self.timeout))

        // Grab the speedometer in the middle and drag it left.
        let preview = app.descendants(matching: .any)["preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: Self.timeout))
        let area = preview.frame
        let video = fitted(aspect: 16.0 / 9.0, in: area)
        let centre = CGPoint(
            x: video.minX + (before.speedometer.minX + before.speedometer.width / 2) / 100 * video.width,
            y: video.minY + (before.speedometer.minY + before.speedometer.height / 2) / 100 * video.height)
        let origin = preview.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: centre.x - area.minX, dy: centre.y - area.minY))
        start.click(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: -video.width / 10, dy: 0)))

        // Both moved about a tenth of the frame to the left.
        let after = (speedometer: frame(of: "Speedometer"), timer: frame(of: "Timer"))
        XCTAssertEqual(after.speedometer.minX, before.speedometer.minX - 10, accuracy: 2)
        XCTAssertEqual(after.timer.minX, before.timer.minX - 10, accuracy: 2)
    }

    /// An object's X, Y, width and height in percent, read from its inspector.
    @MainActor
    func frame(of label: String) -> CGRect {
        sidebarObject(label).click()
        let read = { (id: String) -> Double in
            let field = self.app.textFields[id]
            XCTAssertTrue(field.waitForExistence(timeout: Self.timeout))
            return Double(field.value as? String ?? "") ?? .nan
        }
        return CGRect(
            x: read("object.x"), y: read("object.y"), width: read("object.width"), height: read("object.height"))
    }

    func fitted(aspect: Double, in rect: CGRect) -> CGRect {
        let scale = min(rect.width / aspect, rect.height)
        return CGRect(
            x: rect.midX - scale * aspect / 2, y: rect.midY - scale / 2, width: scale * aspect, height: scale)
    }
}
