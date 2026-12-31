import XCTest

/// What Return in a field leaves alone of what was changed while the field was being typed in (#1058).
extension ObjectEditingUITests {
    /// #1058: a switch of the same object clicked while a number is being typed. Return writes the number, and put
    /// the switch back to what it was when the last digit went in.
    @MainActor
    func testReturnInANumberFieldKeepsASwitchClickedMeanwhile() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        let sweep = app.textFields["gauge.sweep"]
        XCTAssertTrue(sweep.waitForExistence(timeout: Self.timeout), "No sweep field in the Gauge Designer")
        let counterClockwise = inspectorSwitch("Counter-clockwise")
        reveal(counterClockwise)
        expect(counterClockwise, isOn: false, "At first")
        typeOver(sweep, "200", "Sweep")
        counterClockwise.click()
        expect(counterClockwise, isOn: true, "Clicked")
        expectReturnToWrite(in: sweep, "Sweep, with a switch clicked,", over: "Undo Change Direction")
        expect(sweep, toRead: "200")
        expect(counterClockwise, isOn: true, "After Return in Sweep")
    }

    /// A toggle of the inspector's grouped form, which is a switch, by its words: by their row where it is not named for
    /// them.
    @MainActor
    private func inspectorSwitch(_ words: String) -> XCUIElement {
        let named = app.switches[words]
        if named.waitForExistence(timeout: 2) { return named }
        let row = app.staticTexts[words].frame.midY
        let nearest = app.switches.allElementsBoundByIndex.min { abs($0.frame.midY - row) < abs($1.frame.midY - row) }
        guard let nearest, abs(nearest.frame.midY - row) < 12 else {
            XCTFail("No switch beside “\(words)”")
            return named
        }
        return nearest
    }
}
