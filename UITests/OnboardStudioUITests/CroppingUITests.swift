import XCTest

// ci-shard: 3
/// Cropping a video on the preview (#276): the crop drawn over the whole picture, its edges
/// dragged, the picture turned from the bar, and the session one undo step.
final class CroppingUITests: OnboardStudioUITestCase {
    var crop: XCUIElement { app.descendants(matching: .any)["preview.crop"] }
    var top: XCUIElement { app.textFields["crop.top.value"] }
    var left: XCUIElement { app.textFields["crop.left.value"] }
    var rotation: XCUIElement { app.popUpButtons["crop.rotation"] }

    @MainActor
    func openCropping() {
        launch()
        addFixtureVideo()
        sidebarInput("test-3s").click()
        let button = app.buttons["crop.onPreview"]
        XCTAssertTrue(button.waitForExistence(timeout: Self.timeout), "No Crop on Preview in the video inspector")
        reveal(button)
        button.click()
        XCTAssertTrue(crop.waitForExistence(timeout: Self.timeout), "No crop on the preview")
    }

    /// An edge dragged in cuts the picture; Rotate Right turns it; Done is one step, Crop Clip,
    /// that ⌘Z takes back whole.
    @MainActor
    func testDraggingAnEdgeAndTurningIsOneUndoStep() throws {
        openCropping()
        let edge = crop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        edge.click(forDuration: 0.2, thenDragTo: crop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        XCTAssertEqual(Double(top.value as? String ?? "") ?? 0, 20, accuracy: 3, "The top edge did not come in")
        app.buttons["Rotate Right"].firstMatch.click()
        XCTAssertEqual(rotation.value as? String, "90°")
        app.buttons["framing.done"].click()
        XCTAssertTrue(app.buttons["framing.done"].waitForNonExistence(timeout: Self.timeout))
        XCTAssertEqual(undoRedoTitles().undo, "Undo Crop Clip")
        app.typeKey("z", modifierFlags: .command)
        expect(top, toRead: "0", settled: true)
        XCTAssertEqual(rotation.value as? String, "0°")
    }

    /// #759: the crop tool's reset is called Reset Crop, as it is in the inspectors, and a session
    /// that ends on it is the same step of Undo. At the window's narrowest, as on CI's 1024-point
    /// screen, the bar keeps every button on it, whole.
    @MainActor
    func testResetCropInTheToolIsTheSameStep() throws {
        openCropping()
        let window = app.windows.firstMatch
        let wide = window.frame.width
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: -1000, dy: 0)))
        addTeardownBlock { @MainActor in
            guard window.exists else { return }
            let back = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
                CGVector(dx: -2, dy: -2))
            back.click(forDuration: 0.3, thenDragTo: back.withOffset(CGVector(dx: wide - window.frame.width, dy: 0)))
        }
        // Left of the inspector, whose own Crop on Preview button marks where it begins.
        let inspector = app.buttons["crop.onPreview"].frame.minX
        for id in ["framing.reset", "framing.cancel", "framing.done"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.isHittable, "\(id) is off the bar at the window's narrowest")
            XCTAssertLessThan(button.frame.maxX, inspector, "\(id) runs under the inspector")
        }
        choosePopUpItem("Square", in: app.popUpButtons["crop.aspect"])
        expect(left, toRead: "22", settled: true)
        app.buttons["framing.done"].click()
        XCTAssertTrue(app.buttons["framing.done"].waitForNonExistence(timeout: Self.timeout))

        let button = app.buttons["crop.onPreview"]
        reveal(button)
        button.click()
        let reset = app.buttons["framing.reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: Self.timeout), "No reset in the crop tool")
        XCTAssertEqual(name(of: reset), "Reset Crop", "The crop tool's button is not Reset Crop")
        reset.click()
        app.buttons["framing.done"].click()
        XCTAssertTrue(app.buttons["framing.done"].waitForNonExistence(timeout: Self.timeout))
        expect(left, toRead: "0", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Reset Crop")
    }

    /// #759: the Camera object's inspector says what its video's crop is, resets it, and leads
    /// to the video's own controls.
    @MainActor
    func testTheCameraObjectHasTheCrop() throws {
        openCropping()
        choosePopUpItem("Square", in: app.popUpButtons["crop.aspect"])
        expect(left, toRead: "22", settled: true)
        app.buttons["framing.done"].click()
        XCTAssertTrue(app.buttons["framing.done"].waitForNonExistence(timeout: Self.timeout))

        sidebarObject("Camera").click()
        let summary = app.staticTexts["cameraCrop.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout), "No crop in the Camera object's inspector")
        reveal(summary)
        XCTAssertTrue(text(of: summary).hasPrefix("Left 22%"), "The crop is not said: \(text(of: summary))")
        let reset = app.buttons["cameraCrop.reset"]
        reveal(reset)
        XCTAssertEqual(name(of: reset), "Reset Crop")
        reset.click()
        expect(summary, toRead: "Whole picture", settled: true)
        XCTAssertEqual(undoRedoTitles().undo, "Undo Reset Crop")

        let show = app.buttons["cameraCrop.showVideo"]
        reveal(show)
        show.click()
        XCTAssertTrue(top.isThere(within: Self.timeout), "Show Crop Settings did not open the video's")
    }

    /// A button's words: its label on macOS 26, its title on macOS 27 (uitests.md).
    func name(of button: XCUIElement) -> String { button.label.isEmpty ? button.title : button.label }

    /// A fixed shape is applied at once, as large as it fits; Cancel puts the picture back.
    @MainActor
    func testASquareIsFittedAndCancelPutsItBack() throws {
        openCropping()
        choosePopUpItem("Square", in: app.popUpButtons["crop.aspect"])
        // A square of a 16:9 picture keeps 9/16 of its width: 22 % comes off either side.
        expect(left, toRead: "22", settled: true)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["framing.done"].waitForNonExistence(timeout: Self.timeout))
        expect(left, toRead: "0", settled: true)
        XCTAssertNotEqual(undoRedoTitles().undo, "Undo Crop Clip")
    }
}
