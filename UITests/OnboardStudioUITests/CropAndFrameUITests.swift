import XCTest

// ci-shard: 2
/// A video's own Crop, and the Frame every video shares (#274).
final class CropAndFrameUITests: OnboardStudioUITestCase {
    /// Crop holds the edges, rotation and flip together, and Reset Crop puts all of them back.
    @MainActor
    func testResetCropPutsBackEdgesAndRotation() throws {
        launch()
        addFixtureVideo()
        sidebarInput("test-3s").click()
        let top = app.textFields["crop.top.value"]
        XCTAssertTrue(top.waitForExistence(timeout: Self.timeout), "No Crop section in the video inspector")
        reveal(top)
        top.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("12\t")
        expect(top, toRead: "12", settled: true)
        let rotation = app.popUpButtons["crop.rotation"]
        choosePopUpItem("90°", in: rotation)
        XCTAssertEqual(rotation.value as? String, "90°")

        let reset = app.buttons["crop.reset"]
        reveal(reset)
        reset.click()
        expect(top, toRead: "0", settled: true)
        XCTAssertEqual(rotation.value as? String, "0°", "Reset Crop left the picture turned")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Reset Crop")
    }

    /// A camera whose shape is not the frame's is cropped to fill it when it is added, as a step
    /// of Undo that puts the bars back (#705).
    @MainActor
    func testACameraOfAnotherShapeFillsTheFrame() throws {
        launch()
        testing("More Fixtures", "Add Fixture Video (4:3)")
        expectStatus(containing: "to fill the frame", settled: true)
        sidebarInput("test-4x3-1s").click()
        let top = app.textFields["crop.top.value"]
        let left = app.textFields["crop.left.value"]
        XCTAssertTrue(top.waitForExistence(timeout: Self.timeout), "No Crop section in the video inspector")
        reveal(top)
        // 4:3 in 16:9: an eighth off the top and the bottom, the sides whole. The field shows whole
        // per cents, and which way 12.5 goes is the system's to say.
        let eighth = NSPredicate(format: "value IN %@", ["12", "12.5", "13"])
        for edge in [top, app.textFields["crop.bottom.value"]] {
            let cut = XCTNSPredicateExpectation(predicate: eighth, object: edge)
            XCTAssertEqual(
                XCTWaiter().wait(for: [cut], timeout: Self.timeout), .completed,
                "The 4:3 clip was not cut an eighth: \(edge.value ?? "nil")")
        }
        expect(left, toRead: "0", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Fill the Frame")

        app.typeKey("z", modifierFlags: .command)
        expect(top, toRead: "0", settled: true)
        XCTAssertTrue(sidebarInput("test-4x3-1s").exists, "Undoing the fill took the video away")
    }

    /// #759: the four fields under a chapter in Clips are two to a row, each labelled on one line
    /// above it, and the buttons under them whole, at the size the window first opens. Four in a
    /// row squeezed each label to a letter a line and cut two buttons to "…".
    @MainActor
    func testAChaptersFieldsAreLabelledOnOneLine() throws {
        launch()
        testing("More Fixtures", "Add Fixture Video With a Second File")
        XCTAssertTrue(sidebarInput("test-3s").isReady(within: Self.timeout), "Video not listed")
        sidebarInput("test-3s").click()
        let window = projectWindows.firstMatch
        let reference = app.textFields["clip.0.in"]
        XCTAssertTrue(reference.waitForExistence(timeout: Self.timeout), "No fields under the second file")
        reveal(reference)
        let names = ["in": "In (s)", "out": "Out (s)", "gap": "Gap before (s)", "speed": "Speed"]
        for field in ["in", "out", "gap", "speed"] {
            let label = app.staticTexts["clip.0.\(field).label"]
            XCTAssertTrue(label.exists, "No label for \(field)")
            // A caption's line is about 14 pt; two lines would be twice that.
            XCTAssertLessThan(label.frame.height, 22, "The \(field) label wraps: \(label.frame)")
            XCTAssertGreaterThan(label.frame.width, 15, "The \(field) label is squeezed: \(label.frame)")
            let input = app.textFields["clip.0.\(field)"]
            expect(input, isNamedOnce: names[field] ?? "")
            XCTAssertGreaterThan(input.frame.width, 40, "The \(field) field is squeezed: \(input.frame)")
            XCTAssertLessThanOrEqual(input.frame.maxX, window.frame.maxX, "The \(field) field is off the window")
        }
        // Two to a row: In and Out side by side, Gap before and Speed under them.
        let gap = app.textFields["clip.0.gap"]
        XCTAssertGreaterThan(gap.frame.minY, reference.frame.maxY, "Gap before is not under In")
        XCTAssertEqual(app.textFields["clip.0.out"].frame.minY, reference.frame.minY, accuracy: 2)
        for (title, width) in [("Add Files…", 60.0), ("Add Following Chapters", 130.0)] {
            let button = app.buttons[title]
            reveal(button)
            XCTAssertTrue(button.exists, "No \(title)")
            XCTAssertLessThanOrEqual(button.frame.maxX, window.frame.maxX, "\(title) is off the window")
            XCTAssertGreaterThan(button.frame.width, width, "\(title) is cut short")
        }
    }

    /// Frame is in the project inspector, and moving it needs a zoom first.
    @MainActor
    func testFrameIsInTheProjectInspector() throws {
        launch()
        addFixtureVideo()
        app.typeKey("a", modifierFlags: [.command, .shift])
        let zoom = app.textFields["frame.zoom.value"]
        let horizontal = app.sliders["frame.horizontal"]
        XCTAssertTrue(zoom.waitForExistence(timeout: Self.timeout), "No Frame section in the project inspector")
        reveal(horizontal)
        XCTAssertFalse(horizontal.isEnabled, "The frame can move before it is zoomed")
        zoom.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("2\t")
        XCTAssertTrue(horizontal.isEnabled, "Zoomed in, the frame cannot move")
        XCTAssertEqual(undoRedoTitles().undo, "Undo Zoom Frame")
    }
}
