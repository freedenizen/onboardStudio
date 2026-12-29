import XCTest

// ci-shard: 4
/// J101: how a car's data is worked on, set once in the Logbook, and what one session has otherwise (#935).
/// All Sessions is looked at and not written: its calculated fields are this Mac's own Settings.
final class ProcessingUITests: OnboardStudioUITestCase {
    private var smoothing: XCUIElement { app.popUpButtons["processing.smoothing"] }
    private var smoothingInForce: XCUIElement { app.staticTexts["processing.smoothing.summary"] }
    private var explanation: XCUIElement { app.staticTexts["processing.explanation"] }
    private var nameField: XCUIElement { app.textFields["calculated.name"] }
    private var expression: XCUIElement { app.textFields["calculated.expression"] }
    private var keep: XCUIElement { app.buttons["calculated.keep"] }

    /// The fixtures in one car, and the Attributes window on that car, with its Processing view.
    @MainActor
    private func showProcessing() {
        addTheFixtureDay()
        mapAttributes(ofSessionFrom: "coaching-laps")
        let view = segment("Processing")
        XCTAssertTrue(view.isReady(within: Self.timeout), "No Processing view in the Attributes window")
        view.click()
        expect(explanation, toContain: "Every session in this car")
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement, _ what: String) {
        XCTAssertTrue(field.isReady(within: Self.timeout), "No \(what)")
        field.click()
        expectKeyboardFocus(in: field, what)
        app.typeKey("a", modifierFlags: .command)
        app.typeText(text)
    }

    @MainActor
    private func startAField() {
        let add = app.buttons["processing.fields.add"]
        XCTAssertTrue(add.isThere(within: Self.timeout), "No way to add a calculated field")
        reveal(add)
        add.click()
        XCTAssertTrue(nameField.isThere(within: Self.timeout), "The sheet of a new field did not open")
    }

    private func field(_ name: String) -> XCUIElement { app.staticTexts["processing.field.\(name)"] }

    /// Smoothing set for the car is in force for its session, which can say Off over it, follow it again, and
    /// have each step taken back.
    @MainActor
    func testASettingOfTheCarReachesItsSessionWhichCanSayOtherwise() throws {
        showProcessing()
        expect(app.staticTexts["processing.times"], toContain: "never move with these settings")
        for (identifier, title) in [
            ("speed", "Speed from GPS"), ("heading", "Heading from GPS"), ("resampling", "Resampling"),
            ("smoothing", "Smoothing"),
        ] {
            expect(app.popUpButtons["processing.\(identifier)"], isNamedOnce: title)
        }
        expect(smoothingInForce, toContain: "Off · by default")
        choosePopUpItem("1 s", in: smoothing)
        expect(smoothingInForce, toContain: "1 s · set here")

        chooseScope("This Session")
        expect(explanation, toContain: "This session only")
        expect(smoothingInForce, toContain: "1 s · from this car", settled: true)
        expect(smoothing, toRead: "Automatic (1 s)")
        choosePopUpItem("Off", in: smoothing)
        expect(smoothingInForce, toContain: "Off · set here, over 1 s from this car")
        choosePopUpItem("Automatic (1 s)", in: smoothing)
        expect(smoothingInForce, toContain: "1 s · from this car")

        menu("Edit", "Undo Change Smoothing")
        expect(smoothingInForce, toContain: "Off · set here, over 1 s from this car")
        menu("Edit", "Undo Change Smoothing")
        expect(smoothingInForce, toContain: "1 s · from this car")
        menu("Edit", "Undo Change Smoothing")
        expect(smoothingInForce, toContain: "Off · by default")
    }

    /// An expression is checked as it is typed; a session sees its car's field and cannot change it there, and
    /// one of the same name says what it replaces before it is added and after.
    @MainActor
    func testACalculatedFieldOfTheSessionReplacesItsCars() throws {
        showProcessing()
        XCTAssertTrue(
            app.staticTexts["processing.fields.empty"].isThere(within: Self.timeout), "Nothing says what a field is")
        startAField()
        expect(nameField, isNamedOnce: "Name")
        expect(expression, isNamedOnce: "Expression")
        expect(app.textFields["calculated.unit"], isNamedOnce: "Unit")
        type("kph", into: nameField, "The name")
        type("speed *", into: expression, "The expression")
        expect(app.staticTexts["calculated.problem"], toContain: "missing at the end")
        XCTAssertFalse(keep.isEnabled, "A field that cannot be read can be added")
        app.typeText(" 3.6")
        XCTAssertTrue(app.staticTexts["calculated.problem"].waitForNonExistence(timeout: Self.timeout))
        XCTAssertTrue(keep.isReady(within: Self.timeout) && keep.isEnabled, "A good field cannot be added")
        keep.click()
        expect(field("kph"), toContain: "speed * 3.6")
        expect(app.buttons["processing.field.kph.edit"], isNamedOnce: "Edit kph")
        expect(app.buttons["processing.field.kph.remove"], isNamedOnce: "Remove kph")

        chooseScope("This Session")
        expect(field("kph"), toContain: "from this car", settled: true)
        XCTAssertFalse(app.buttons["processing.field.kph.edit"].exists, "The car's field is changed at the session")
        startAField()
        type("kph", into: nameField, "The name")
        expect(app.staticTexts["calculated.replaces"], toContain: "Replaces the one from this car: speed * 3.6")
        // Longer than the field once was wide, which moved the rows as it was typed (#1041).
        let (place, foot) = (expression.frame, keep.frame)
        type("if(speed * 3.6 > 250, 250, speed * 3.6)", into: expression, "The expression")
        expect(expression, toRead: "if(speed * 3.6 > 250, 250, speed * 3.6)")
        XCTAssertEqual(expression.frame, place, "The sheet rearranged itself as the expression was typed")
        XCTAssertEqual(keep.frame, foot, "The sheet changed size as the expression was typed")
        type("speed * 4", into: expression, "The expression")
        app.typeKey(.return, modifierFlags: [])
        expect(field("kph"), toContain: "Replaces the one from this car")

        menu("Edit", "Undo Add Calculated Field")
        // The car's row again: the session's own said where the other is from as well.
        XCTAssertTrue(app.buttons["processing.field.kph.edit"].waitForNonExistence(timeout: Self.timeout))
        expect(field("kph"), toContain: "speed * 3.6")
        XCTAssertFalse(text(of: field("kph")).contains("Replaces"), "The session's field is still there")
    }

    @MainActor
    private func add(_ name: String, _ text: String) {
        startAField()
        type(name, into: nameField, "The name")
        type(text, into: expression, "The expression")
        app.typeKey(.return, modifierFlags: [])
        expect(field(name), toContain: text)
    }

    /// A field is changed and removed, each a step of Undo; one given up is none. A field that reads the one
    /// removed says that it finds nothing.
    @MainActor
    func testAFieldIsChangedGivenUpAndRemoved() throws {
        showProcessing()
        add("half", "speed / 2")
        add("quarter", "[aux:half] / 2")

        app.buttons["processing.field.half.edit"].click()
        type("speed / 3", into: expression, "The expression")
        keep.click()
        expect(field("half"), toContain: "speed / 3")

        app.buttons["processing.field.half.edit"].click()
        type("speed / 4", into: expression, "The expression")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(expression.waitForNonExistence(timeout: Self.timeout), "Escape does not close the sheet")
        expect(field("half"), toContain: "speed / 3")

        app.buttons["processing.field.half.remove"].click()
        XCTAssertTrue(field("half").waitForNonExistence(timeout: Self.timeout), "The field was not removed")
        expect(field("quarter"), toContain: "no “aux:half” to read")
        menu("Edit", "Undo Remove Calculated Field")
        expect(field("half"), toContain: "speed / 3")
        // What was given up is no step: the next is the change that was saved.
        menu("Edit", "Undo Change Calculated Field")
        expect(field("half"), toContain: "speed / 2")
    }

    /// Edit ▸ Add Calculated Field… is there in every view of the window and dimmed where it cannot act; with a
    /// field in the sheet neither it nor being sent to the same level again takes away what is typed.
    @MainActor
    func testWhatIsTypedStaysInTheSheet() throws {
        showProcessing()
        menu("Edit", "Add Calculated Field…")
        type("mine", into: nameField, "The name")
        expectAddIsDimmed("with a field in the sheet")
        // On the same car, from the Logbook.
        menu("Window", "Logbook")
        menu("Session", "Map Attributes…")
        expect(nameField, toRead: "mine", settled: true)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(nameField.waitForNonExistence(timeout: Self.timeout), "Escape does not close the sheet")
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["attributes.explanation"].isThere(within: Self.timeout), "No attribute table")
        expectAddIsDimmed("in the attribute table")
    }

    @MainActor
    private func expectAddIsDimmed(_ when: String) {
        let edit = app.menuBarItems["Edit"]
        edit.click()
        let item = edit.menus.menuItems["Add Calculated Field…"]
        XCTAssertTrue(item.waitForExistence(timeout: Self.timeout), "No Add Calculated Field… \(when)")
        XCTAssertFalse(item.isEnabled, "Add Calculated Field… can be chosen \(when)")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// For all sessions there are calculated fields alone, and the view says where the rest is set.
    @MainActor
    func testAllSessionsSaysWhereTheSettingsAre() throws {
        showProcessing()
        chooseScope("All Sessions")
        expect(app.staticTexts["processing.noSettings"], toContain: "for a car or for one session")
        XCTAssertFalse(smoothing.exists, "Smoothing is offered for all sessions")
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(
            app.staticTexts["attributes.explanation"].isThere(within: Self.timeout), "⌘1 does not show the table")
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["processing.noSettings"].isThere(within: Self.timeout), "⌘3 does not come back")
    }
}
