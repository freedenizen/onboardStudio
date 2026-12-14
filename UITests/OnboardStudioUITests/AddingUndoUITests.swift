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
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Data not listed")
        menu("Project", "Show Project Details")
        let track = app.textFields["details.track"]
        XCTAssertTrue(track.waitForExistence(timeout: Self.timeout), "No Details section")
        // Filled in once the file had loaded: a follow-up of adding it.
        expect(track, toRead: "Test Circuit")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Add Data")

        menu("Edit", "Undo Add Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForNonExistence(timeout: Self.timeout), "Undo left the file")
        XCTAssertEqual(undoRedoTitles().redo, "Redo Add Data")

        menu("Edit", "Redo Add Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Redo left the file out")
        menu("Project", "Show Project Details")
        expect(app.textFields["details.track"], toRead: "Test Circuit")
        let titles = undoRedoTitles()
        XCTAssertEqual(titles.undo, "Undo Add Data")
        XCTAssertEqual(titles.redo, "Redo")
    }

    /// #867: a video dropped with a data file is one step too, with what follows from both.
    @MainActor
    func testAVideoDroppedWithADataFileIsOneStepOfUndo() throws {
        launch()
        testing("More Fixtures", "Drop Fixture Video and Data")
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Data not listed")
        XCTAssertTrue(sidebarInput("test-3s").exists, "Video not listed")
        menu("Project", "Show Project Details")
        expect(app.textFields["details.track"], toRead: "Test Circuit")

        // Out of the details' fields, whose own typing would otherwise be what Undo is about.
        sidebarInput("test-3s").click()
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForNonExistence(timeout: Self.timeout), "Undo left the file")
        XCTAssertFalse(sidebarInput("test-3s").exists, "One Undo left the video")

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(sidebarInput("racechrono-v3").waitForExistence(timeout: Self.timeout), "Redo left the file out")
        XCTAssertTrue(sidebarInput("test-3s").exists, "Redo left the video out")
    }
}
