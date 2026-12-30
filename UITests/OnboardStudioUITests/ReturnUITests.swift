import XCTest

/// What Return in a field leaves alone of what was changed while the field was being typed in (#1058).
extension ObjectEditingUITests {
    /// #1058: a checkbox of the same object clicked while a number is being typed. Return writes the number, and put
    /// the checkbox back to what it was when the last digit went in.
    @MainActor
    func testReturnInANumberFieldKeepsACheckboxClickedMeanwhile() throws {
        launch()
        addFixtureData()
        toolbarMenu("toolbar.addObject", "Speedometer")
        let sweep = app.textFields["gauge.sweep"]
        XCTAssertTrue(sweep.waitForExistence(timeout: Self.timeout), "No sweep field in the Gauge Designer")
        let counterClockwise = app.checkBoxes["Counter-clockwise"]
        reveal(counterClockwise)
        expect(counterClockwise, isOn: false, "At first")
        typeOver(sweep, "200", "Sweep")
        counterClockwise.click()
        expect(counterClockwise, isOn: true, "Clicked")
        expectReturnToWrite(in: sweep, "Sweep, with a checkbox clicked,", over: "Undo Change Direction")
        expect(sweep, toRead: "200")
        expect(counterClockwise, isOn: true, "After Return in Sweep")
    }
}

extension AttributeMappingUITests {
    /// #1058: a unit chosen while the attribute's column is being typed. Return writes the column, and put the unit
    /// back to what it was when the last letter went in.
    @MainActor
    func testReturnInAColumnKeepsAUnitChosenMeanwhile() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let column = app.textFields["attribute.speed.source"]
        XCTAssertTrue(column.isThere(within: Self.timeout), "No Speed row in the attribute table")
        // No column of the file's, so none is suggested and Return is the field's own.
        typeOver(column, "wheel_speed", "Speed's column")
        let reads = app.popUpButtons["attribute.speed.sourceUnit"]
        choosePopUpItem("mph", in: reads)
        expect(reads, toContain: "mph", settled: true)
        expectKeyboardFocus(in: column, "Speed's column, with a unit chosen,")
        app.typeKey(.return, modifierFlags: [])
        // Both steps have the one name in the Edit menu; the row says when the column is written.
        expect(app.staticTexts["attribute.speed"], toContain: "wheel_speed", settled: true)
        expect(reads, toContain: "mph")
    }
}
