import XCTest

// ci-shard: 1
/// J82: keep a camera's speed out of the video where its GPS had no proper fix (#780). A data
/// input's inspector leaves those readings out of what objects show in a new project, bridges a
/// short stretch, and both settings undo by name.
final class UnsoundSpeedUITests: OnboardStudioUITestCase {
    @MainActor
    func testTheInspectorSetsTheBridgeAndUndoesIt() throws {
        launch()
        addFixtureData()
        sidebarInput("racerender-basic").click()

        // A toggle in the inspector's grouped form is a switch.
        let leaveOut = app.switches["data.leaveOutUnsoundSpeed"]
        XCTAssertTrue(leaveOut.waitForExistence(timeout: Self.timeout), "No Unsound GPS section for the data")
        reveal(leaveOut)
        XCTAssertEqual(leaveOut.value as? Int, 1, "A new project does not leave the readings out")
        let note = app.staticTexts["data.unsoundSpeedNote"]
        XCTAssertTrue(note.exists, "The section does not say what the file has")

        let box = app.textFields["data.unsoundBridge.value"]
        XCTAssertTrue(box.waitForExistence(timeout: Self.timeout), "No Bridge up to")
        reveal(box)
        XCTAssertEqual(box.value as? String, "3", "The bridge is not 3 s at first")
        box.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("5\t")
        expect(box, toRead: "5", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Change Speed Bridge")
        app.typeKey("z", modifierFlags: .command)
        expect(box, toRead: "3", settled: true)

        reveal(leaveOut)
        leaveOut.click()
        XCTAssertTrue(box.waitForNonExistence(timeout: Self.timeout), "The bridge shows with every reading shown")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Show Every Speed Reading")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(box.waitForExistence(timeout: Self.timeout), "Undo did not leave the readings out again")
        XCTAssertEqual(leaveOut.value as? Int, 1)
    }
}
