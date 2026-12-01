import XCTest

// ci-shard: 4
/// #111, #89 and #192: telling the app where an attribute comes from and what it is read and
/// shown in, from the window that does it.
final class AttributeMappingUITests: OnboardStudioUITestCase {
    /// Opens the attribute window on the data input that was added, which is the scope every one
    /// of these tests works in.
    @MainActor
    func openWindowOnTheFixtureInput(_ label: String = "racerender-basic") {
        sidebarInput(label).click()
        let open = app.buttons["attributes.open"]
        XCTAssertTrue(open.waitForExistence(timeout: Self.timeout), "No way to open the attribute window")
        reveal(open)
        open.click()
        expectAttributeWindow()
        chooseScope(label)
    }

    @MainActor
    func testMapsAnAttributeToAColumnAndUnits() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        // Reading the column as mph and showing it in km/h are two separate choices; making the
        // first must not make the second.
        let reads = app.popUpButtons["attribute.speed.sourceUnit"]
        XCTAssertTrue(reads.waitForExistence(timeout: Self.timeout), "No Speed row in the attribute table")
        choosePopUpItem("mph", in: reads)
        XCTAssertTrue(
            text(of: app.staticTexts["attribute.speed"]).contains("mph"),
            "The row does not report the unit it now reads")

        choosePopUpItem("km/h", in: app.popUpButtons["attribute.speed.displayUnit"])
        XCTAssertTrue(
            text(of: app.staticTexts["attribute.speed"]).contains("mph → km/h"),
            "The row does not report reading one unit and showing another")
    }

    /// An attribute the file does not supply is still mappable — that is the point of asking the
    /// question attribute-first — but it stays out of the way until asked for.
    @MainActor
    func testHidesAttributesTheFileDoesNotSupplyUntilAsked() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let showAll = app.descendants(matching: .any).matching(identifier: "attributes.showAll").firstMatch
        XCTAssertTrue(showAll.waitForExistence(timeout: Self.timeout), "No way to see every attribute")
        let pressure = app.staticTexts["attribute.brakePressureFront"]
        XCTAssertFalse(pressure.exists, "An attribute the file does not supply is shown unasked")

        showAll.click()
        XCTAssertTrue(
            pressure.waitForExistence(timeout: Self.timeout), "Showing every attribute left one out")
    }

    /// The window edits whichever level is chosen, and the global mapping is reachable without a
    /// project being open at all.
    @MainActor
    func testTheWindowEditsTheLevelItIsPointedAt() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        chooseScope("All projects")
        // The global mapping is still editable: a column can be typed even for a file that is
        // not open, which is what a mapping meant to apply to every later import needs.
        XCTAssertTrue(app.textFields["attribute.speed.source"].waitForExistence(timeout: Self.timeout))
        chooseScope("This project")
        XCTAssertTrue(app.popUpButtons["attribute.speed.sourceUnit"].waitForExistence(timeout: Self.timeout))
    }

    /// #196: a row nobody has pinned is still being fed by a column, and the table has to say
    /// which. The fixture's Speed comes from a column called `Speed`, and nothing is mapped.
    @MainActor
    func testARowSaysWhichColumnItIsFedBy() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let row = app.staticTexts["attribute.speed"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No Speed row")
        XCTAssertTrue(
            text(of: row).lowercased().contains("speed"),
            "The row does not name the column it comes from: \(text(of: row))")

        // And the field's placeholder names it, rather than a bare "Automatic".
        let source = app.textFields["attribute.speed.source"]
        XCTAssertTrue(source.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(
            (source.placeholderValue ?? "").contains("Automatic ("),
            "Automatic does not say what it resolves to: \(source.placeholderValue ?? "nil")")
    }

    /// Whether keyboard focus is in `element`: the field editor that takes the typing is the
    /// field's child, so the field itself may not report focus while it is being edited.
    @MainActor
    func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        if (element.value(forKey: "hasKeyboardFocus") as? Bool) == true { return true }
        return element.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch.exists
    }

    /// The text fields of the table, top to bottom, which is the order Tab has to visit them in.
    @MainActor
    func tableTextFields() -> [XCUIElement] {
        let field = "identifier ENDSWITH '.source' OR identifier ENDSWITH '.threshold'"
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'attribute.' AND (\(field))")
        return app.textFields.matching(predicate).allElementsBoundByIndex
            .filter { $0.isHittable }
            .sorted { $0.frame.minY < $1.frame.minY }
    }

    /// #200: Tab walks the table in reading order — down the rows, one text field after the next —
    /// whether or not the Mac's Keyboard navigation setting sends it through the pop-ups too.
    @MainActor
    func testTabWalksTheTableInReadingOrder() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let fields = tableTextFields()
        XCTAssertGreaterThanOrEqual(fields.count, 3, "Too few rows to walk")
        fields[0].click()
        XCTAssertTrue(hasKeyboardFocus(fields[0]), "Clicking the first field did not focus it")
        for next in fields.dropFirst().prefix(2) {
            // Up to four stops per row: the field, its column menu and the two unit pop-ups.
            var arrived = false
            for _ in 0..<4 where !arrived {
                app.typeKey(.tab, modifierFlags: [])
                arrived = hasKeyboardFocus(next)
            }
            XCTAssertTrue(arrived, "Tab did not reach \(next.identifier) in reading order")
        }
    }

    /// #200: the whole of mapping an attribute, without the mouse — ⌘F to the filter, a word,
    /// Return to the first row it leaves, a column name, Return.
    @MainActor
    func testFilterAndReturnMapAnAttributeWithoutTheMouse() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        app.typeKey("f", modifierFlags: .command)
        app.typeText("pressure (front)")
        // Filtering searches every attribute, not only the ones this file supplies.
        let row = app.staticTexts["attribute.brakePressureFront"]
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "The filter did not find the attribute")
        XCTAssertFalse(app.staticTexts["attribute.speed"].exists, "The filter left other attributes in")

        app.typeText("\n")
        let source = app.textFields["attribute.brakePressureFront.source"]
        XCTAssertTrue(hasKeyboardFocus(source), "Return in the filter did not go to the row")
        app.typeText("brake_pressure_front\n")
        expect(row, toContain: "brake_pressure_front")
    }

    /// #200: Escape abandons a column name half typed, and the row is as it was.
    @MainActor
    func testEscapeAbandonsATypedColumn() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let source = app.textFields["attribute.speed.source"]
        XCTAssertTrue(source.waitForExistence(timeout: Self.timeout))
        source.click()
        source.typeText("nonsense")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(source.value as? String ?? "", "", "Escape left the typing in the field")
        XCTAssertFalse(
            text(of: app.staticTexts["attribute.speed"]).contains("nonsense"), "The abandoned column was mapped")
    }

    /// #200: Project ▸ Map Attributes… (⌥⌘A) opens the window on the data file that is selected,
    /// which is the file the user was looking at when they asked.
    @MainActor
    func testTheShortcutOpensTheWindowOnTheSelectedFile() throws {
        launch()
        addFixtureData()
        sidebarInput("racerender-basic").click()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(app.staticTexts["attributes.explanation"], toContain: "This file only")
    }

    /// #755 (J61, J13): a project from a RaceChrono archive, whose engine channels have only the
    /// logger's numbers, with the Classic Dash on it. The next step says why its gauges draw nothing,
    /// whole even in a narrow window; Map Attributes… lists the attributes they wait for with
    /// *Show every attribute* off and puts the keyboard on the first; the window says what the
    /// inspector says about numbered channels; a numbered channel's entry in a column menu carries
    /// its range; and mapping one makes its row ordinary and the count of gauges drop.
    @MainActor
    func testTheNextStepLeadsToTheAttributesTheGaugesWaitFor() throws {
        let title = makeAProjectFromTheArchiveWithClassicDash()
        expect(title, toRead: "Next step: Give 3 gauges their data")
        expectTheBarToSayWhyInFull(below: title)

        app.buttons["nextStep.action"].click()
        expectAttributeWindow()
        let showAll = app.descendants(matching: .any).matching(identifier: "attributes.showAll").firstMatch
        XCTAssertTrue(showAll.waitForExistence(timeout: Self.timeout))
        XCTAssertEqual(showAll.value as? Int, 0, "Show every attribute is on")
        for attribute in ["rpm", "gear", "lateralG", "longitudinalG"] {
            let row = app.staticTexts["attribute.\(attribute)"]
            XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "\(attribute) is not listed")
            XCTAssertTrue(text(of: row).contains("has no data"), "\(attribute) does not say why: \(text(of: row))")
        }
        XCTAssertFalse(app.staticTexts["attribute.brakePressureFront"].exists, "Every attribute is listed")
        XCTAssertFalse(text(of: app.staticTexts["attribute.speed"]).contains("no data"), "Speed has its data")
        let rpmSource = app.textFields["attribute.rpm.source"]
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.hasKeyboardFocus(rpmSource) }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: Self.timeout), .completed, "RPM's column has no focus")

        let notice = app.descendants(matching: .any).matching(identifier: "attributes.window.unnamed").firstMatch
        XCTAssertTrue(
            notice.waitForExistence(timeout: Self.timeout), "The window does not say the channels have no names")
        XCTAssertTrue(text(of: notice).contains("2 channels have no name"), "Notice: \(text(of: notice))")
        XCTAssertTrue(
            app.buttons["attributes.window.unnamed.help"].exists, "No way from the notice to the guide")

        let menuButton = app.menuButtons["attribute.rpm.source.menu"]
        menuButton.click()
        let entries = menuButton.menus.menuItems
        let numbered = entries.matching(NSPredicate(format: "title BEGINSWITH 'canbus_10024 — '")).firstMatch
        XCTAssertTrue(numbered.waitForExistence(timeout: Self.timeout), "The numbered channel has no range")
        XCTAssertTrue(numbered.title.contains(" to "), "Not a range: \(numbered.title)")
        XCTAssertFalse(
            entries.matching(NSPredicate(format: "title BEGINSWITH 'speed — '")).firstMatch.exists,
            "A named column is given a range")
        numbered.click()

        let rpm = app.staticTexts["attribute.rpm"]
        let ordinary = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "NOT (label CONTAINS 'no data') AND NOT (value CONTAINS 'no data')"),
            object: rpm)
        XCTAssertEqual(XCTWaiter().wait(for: [ordinary], timeout: Self.timeout * 2), .completed, "RPM still waits")
        XCTAssertEqual(rpmSource.value as? String, "canbus_10024", "The column's own name is not what was mapped")
        expect(title, toRead: "Next step: Give 2 gauges their data")
    }

    /// A video, the RaceChrono archive lined up with it by a frame, and the Classic Dash: its
    /// tachometer, gear and G plot have nothing to draw. Returns the next step's title.
    @MainActor
    private func makeAProjectFromTheArchiveWithClassicDash() -> XCUIElement {
        launch()
        addFixtureVideo()
        testing("More Fixtures", "Add Fixture Data (RaceChrono Archive)")
        XCTAssertTrue(sidebarInput("session").waitForExistence(timeout: Self.timeout), "Archive not listed")
        // Lined up, by a hundredth of a second in the file's inspector, so the next step is past
        // lining up.
        sidebarInput("session").click()
        let offset = app.textFields["sync.offset"]
        XCTAssertTrue(offset.waitForExistence(timeout: Self.timeout), "No offset in the file's inspector")
        reveal(offset)
        offset.doubleClick()
        app.typeKey("a", modifierFlags: .command)
        offset.typeText("0.01\r")
        expect(offset, toRead: "0.01")
        menu("Project", "Apply Template", "Classic Dash")
        let title = app.staticTexts["nextStep.title"]
        XCTAssertTrue(title.waitForExistence(timeout: Self.timeout * 2), "No next step above the preview")
        return title
    }

    /// The bar says the channels are there under numbers, and at the window's narrowest the detail
    /// wraps instead of ending in "…".
    @MainActor
    private func expectTheBarToSayWhyInFull(below title: XCUIElement) {
        let detail = app.staticTexts["nextStep.detail"]
        expect(detail, toContain: "only the logger's numbers")
        let window = app.windows.firstMatch
        let width = window.frame.width
        addTeardownBlock { @MainActor [weak self] in self?.resize(window, by: width - window.frame.width) }
        resize(window, by: -2000)
        XCTAssertGreaterThan(
            detail.frame.height, title.frame.height * 1.5,
            "The detail is one line at the window's narrowest, \(window.frame.width) pt: it is cut off")
        let showAllSteps = app.buttons["nextStep.showAll"]
        XCTAssertLessThanOrEqual(detail.frame.maxX, showAllSteps.frame.minX, "The detail runs under the buttons")
        resize(window, by: width - window.frame.width)
    }

    /// Drags the window's bottom-right corner sideways; it stops at the window's minimum.
    @MainActor
    private func resize(_ window: XCUIElement, by points: CGFloat) {
        guard abs(points) > 1, window.exists else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: points, dy: 0)))
    }
}
