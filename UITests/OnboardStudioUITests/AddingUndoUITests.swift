import XCTest

// J3, as TemplateUITests: adding the media, and what one action of adding them is in Undo.
extension TemplateUITests {
    /// #867: a data file is one step of Undo, *Add Data*, with what the app does to it by itself
    /// once it has loaded — here the details it fills in. It was a step for each, named for things
    /// the user never chose. Undo takes the file out with all of it; Redo puts all of it back.
    @MainActor
    func testAddingADataFileIsOneStepOfUndo() throws {
        launch()
        testing("Add Fixture Data (RaceChrono)")
        XCTAssertTrue(sidebarInput("racechrono-v3").isThere(within: Self.timeout), "Data not listed")
        menu("Video", "Show Video Details")
        let track = app.textFields["details.track"]
        XCTAssertTrue(track.isThere(within: Self.timeout), "No Details section")
        // Filled in once the file had loaded: a follow-up of adding it.
        expect(track, toRead: "Test Circuit", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Add Data")

        menu("Edit", "Undo Add Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForNonExistence(timeout: Self.timeout), "Undo left the file")
        // Nothing of the adding is left behind it to undo.
        expectUndoIsSpent()
        XCTAssertEqual(undoRedoTitles().redo, "Redo Add Data")

        menu("Edit", "Redo Add Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").isThere(within: Self.timeout), "Redo left the file out")
        menu("Video", "Show Video Details")
        expect(app.textFields["details.track"], toRead: "Test Circuit", settled: true)
        let titles = undoRedoTitles()
        XCTAssertEqual(titles.undo, "Undo Add Data")
        XCTAssertEqual(titles.redo, "Redo")
    }

    /// #867, #705: a video dropped with a data file is two steps. Adding them, with what follows
    /// from the data, is one; fitting the frame to the video is one of its own, after it, so Undo
    /// can take back the crop and keep the files.
    @MainActor
    func testAVideoDroppedWithADataFileIsTwoStepsOfUndo() throws {
        launch()
        testing("More Fixtures", "Drop Fixture Video and Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Data not listed")
        XCTAssertTrue(sidebarInput("test-4x3-1s").exists, "Video not listed")
        menu("Video", "Show Video Details")
        expect(app.textFields["details.track"], toRead: "Test Circuit", settled: true)
        // Out of the details' fields, whose own typing would otherwise be what Undo is about.
        sidebarInput("test-4x3-1s").click()
        XCTAssertEqual(undoRedoTitles().undo, "Undo Fill the Frame")

        menu("Edit", "Undo Fill the Frame")
        let adding = undoRedoTitles().undo
        XCTAssertTrue(adding.hasPrefix("Undo Add "), "After the fill, Undo reads “\(adding)”")
        XCTAssertTrue(sidebarInput("racechrono-v3").exists, "Undoing the fill took the data away")
        XCTAssertTrue(sidebarInput("test-4x3-1s").exists, "Undoing the fill took the video away")

        menu("Edit", adding)
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForNonExistence(timeout: Self.timeout), "Undo left the file")
        XCTAssertFalse(sidebarInput("test-4x3-1s").exists, "One Undo left the video")
        expectUndoIsSpent()

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Redo left the file out")
        XCTAssertTrue(sidebarInput("test-4x3-1s").exists, "Redo left the video out")
    }

    /// The Edit menu's first item reads plain Undo and is dimmed: nothing is left to undo.
    func expectUndoIsSpent(file: StaticString = #filePath, line: UInt = #line) {
        let edit = app.menuBarItems["Edit"]
        edit.click()
        let undo = edit.menus.firstMatch.menuItems.element(boundBy: 0)
        XCTAssertTrue(
            undo.waitForExistence(timeout: Self.timeout), "The Edit menu did not open", file: file, line: line)
        XCTAssertEqual(undo.title, "Undo", file: file, line: line)
        XCTAssertFalse(undo.isEnabled, "Undo is offered with nothing to undo", file: file, line: line)
        app.typeKey(.escape, modifierFlags: [])
    }
}
