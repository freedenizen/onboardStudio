import AppKit
import XCTest

// ci-shard: 4
/// #111, #89 and #192: telling the app where an attribute comes from and what it is read and
/// shown in, from the window that does it.
final class AttributeMappingUITests: OnboardStudioUITestCase {
    /// Opens the attribute window on the data input that was added: on its session, which names no car,
    /// and that is the scope every one of these tests works in (#933).
    @MainActor
    func openWindowOnTheFixtureInput(_ label: String = "racerender-basic") {
        selectFollowingData(label)
        let open = app.buttons["attributes.open"]
        XCTAssertTrue(open.waitForExistence(timeout: Self.timeout), "No way to open the attribute window")
        reveal(open)
        open.click()
        expectAttributeWindow()
        expect(app.staticTexts["attributes.explanation"], toContain: "This session only", settled: true)
    }

    @MainActor
    func testMapsAnAttributeToAColumnAndUnits() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        // Reading the column as mph and showing it in km/h are two separate choices; making the
        // first must not make the second.
        let reads = app.popUpButtons["attribute.speed.sourceUnit"]
        XCTAssertTrue(reads.isThere(within: Self.timeout), "No Speed row in the attribute table")
        choosePopUpItem("mph", in: reads)
        XCTAssertTrue(
            text(of: app.staticTexts["attribute.speed"]).contains("mph"),
            "The row does not report the unit it now reads")

        choosePopUpItem("km/h", in: app.popUpButtons["attribute.speed.displayUnit"])
        XCTAssertTrue(
            text(of: app.staticTexts["attribute.speed"]).contains("mph → km/h"),
            "The row does not report reading one unit and showing another")
    }

    /// #1015: the data file's inspector lists what is mapped, and a row is read with what the attribute is read
    /// from, not its name alone, as macOS 27 reads a `LabeledContent` whose parts are combined.
    @MainActor
    func testAMappedAttributesRowInTheInspectorIsReadWithItsAnswer() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()
        let reads = app.popUpButtons["attribute.speed.sourceUnit"]
        XCTAssertTrue(reads.isThere(within: Self.timeout), "No Speed row in the attribute table")
        choosePopUpItem("mph", in: reads)

        // The window's own row has the same identifier. Read as one element, this one is no static text.
        let row = projectWindows.firstMatch.descendants(matching: .any)["attribute.speed"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout * 2), "The inspector does not list what is mapped")
        expect(row, toContain: "Speed: ")
        expect(row, toContain: "mph", settled: true)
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
            pressure.isThere(within: Self.timeout), "Showing every attribute left one out")
    }

    /// The window edits whichever level is chosen, and the global mapping is reachable without a
    /// project being open at all.
    @MainActor
    func testTheWindowEditsTheLevelItIsPointedAt() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        chooseScope("All Sessions")
        // The global mapping is still editable: a column can be typed even for a file that is
        // not open, which is what a mapping meant to apply to every later import needs.
        XCTAssertTrue(app.textFields["attribute.speed.source"].isThere(within: Self.timeout))
        chooseScope("This Session")
        XCTAssertTrue(app.popUpButtons["attribute.speed.sourceUnit"].isThere(within: Self.timeout))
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

    /// #769: the menu beside each *From* field is named for the attribute whose columns it lists,
    /// and stays so once a mapping has rebuilt it. Named by its bare chevron, it was "Go Down".
    @MainActor
    func testColumnMenusKeepTheirNamesAfterAMapping() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        expectMenu("attribute.speed.source.menu", isNamed: "Columns for Speed")
        let speed = app.menuButtons["attribute.speed.source.menu"]
        speed.click()
        let column = speed.menus.menuItems.matching(NSPredicate(format: "title != 'Automatic' AND title != ''"))
            .firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: Self.timeout), "No column in Speed's menu")
        let mapped = column.title
        column.click()
        expect(app.textFields["attribute.speed.source"], toRead: mapped)
        expectMenu("attribute.speed.source.menu", isNamed: "Columns for Speed")
        expectMenu("attribute.rpm.source.menu", isNamed: "Columns for RPM")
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
            // Up to five stops per row: the field, its column menu, the two unit pop-ups and its own menu.
            var arrived = false
            for _ in 0..<5 where !arrived {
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
        expect(row, toContain: "brake_pressure_front", settled: true)
    }

    /// #200: Escape abandons a column name half typed, and the row is as it was.
    @MainActor
    func testEscapeAbandonsATypedColumn() throws {
        launch()
        addFixtureData()
        openWindowOnTheFixtureInput()

        let source = app.textFields["attribute.speed.source"]
        XCTAssertTrue(source.isReady(within: Self.timeout))
        source.click()
        source.typeText("nonsense")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(source.value as? String ?? "", "", "Escape left the typing in the field")
        XCTAssertFalse(
            text(of: app.staticTexts["attribute.speed"]).contains("nonsense"), "The abandoned column was mapped")
    }

    /// #200, #933: Video ▸ Map Attributes… (⌥⌘A) opens the window on the session the selected data file
    /// is, which is the file the user was looking at when they asked.
    @MainActor
    func testTheShortcutOpensTheWindowOnTheSelectedFilesSession() throws {
        launch()
        addFixtureData()
        selectFollowingData()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(app.staticTexts["attributes.explanation"], toContain: "This session only")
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
        let numbered = entries.matching(NSPredicate(format: "title BEGINSWITH 'canbus_29001 — '")).firstMatch
        XCTAssertTrue(numbered.waitForExistence(timeout: Self.timeout), "The numbered channel has no range")
        XCTAssertTrue(numbered.title.contains(" to "), "Not a range: \(numbered.title)")
        XCTAssertFalse(
            entries.matching(NSPredicate(format: "title BEGINSWITH 'speed — '")).firstMatch.exists,
            "A named column is given a range")
        expectTheLikeliestFirst(in: entries)
        numbered.click()

        let rpm = app.staticTexts["attribute.rpm"]
        let ordinary = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "NOT (label CONTAINS 'no data') AND NOT (value CONTAINS 'no data')"),
            object: rpm)
        XCTAssertEqual(XCTWaiter().wait(for: [ordinary], timeout: Self.timeout * 2), .completed, "RPM still waits")
        XCTAssertEqual(rpmSource.value as? String, "canbus_29001", "The column's own name is not what was mapped")
        // Rebuilt by the mapping, the menu is still named for what it lists, not for its chevron
        // (#769).
        expectMenu("attribute.rpm.source.menu", isNamed: "Columns for RPM")
        expect(title, toRead: "Next step: Give 2 gauges their data", settled: true)
        expectTheBarToFocusTheWaitingRowAgain(leavingFocusIn: rpmSource)
        expectAWrongPickToBeSaid()
    }

    /// #817: with the window already open and the keyboard left in RPM's field, the bar's Map
    /// Attributes… puts it in the first row still waiting, the gear's, and not back where it was.
    @MainActor
    private func expectTheBarToFocusTheWaitingRowAgain(leavingFocusIn rpmSource: XCUIElement) {
        rpmSource.click()
        let inRPM = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.hasKeyboardFocus(rpmSource) }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [inRPM], timeout: Self.timeout), .completed, "RPM's column has no focus")
        // The editor to the front, past the open window, as a click on it does.
        app.typeKey("`", modifierFlags: .command)
        let action = app.buttons["nextStep.action"]
        XCTAssertTrue(action.isReady(within: Self.timeout), "No Map Attributes… in the bar")
        action.click()
        expectAttributeWindow()
        let gearSource = app.textFields["attribute.gear.source"]
        let inGear = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.hasKeyboardFocus(gearSource) }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [inGear], timeout: Self.timeout), .completed,
            "The keyboard stayed where it was, not in the gear's column")
    }

    /// #789 (J13): the Attributes list opens with its first row clear of the pinned header, with
    /// the numbered channels' notice above it — the notice once pushed the rows under the header.
    @MainActor
    func testTheListOpensWithItsFirstRowInView() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data (RaceChrono Archive)")
        XCTAssertTrue(sidebarInput("session").isReady(within: Self.timeout), "Archive not listed")
        selectFollowingData("session")
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        let notice = app.descendants(matching: .any).matching(identifier: "attributes.window.unnamed").firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: Self.timeout), "No notice above the table")
        // Any type, as the notice is found: on macOS 27 `staticTexts` never found the header's
        // titles, though the hierarchy listed them as static texts with this identifier (#789).
        let window = app.windows["attributes"]
        let header = window.descendants(matching: .any).matching(identifier: "attributes.header").firstMatch
        if !header.waitForExistence(timeout: Self.timeout) {
            add(XCTAttachment(string: window.debugDescription))
            XCTFail("No header over the table")
            return
        }
        let rows = window.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'attribute.'"))
            .allElementsBoundByIndex.filter { $0.frame.height > 0 }
        let first = try XCTUnwrap(rows.min { $0.frame.minY < $1.frame.minY }, "No rows")
        XCTAssertGreaterThanOrEqual(
            first.frame.minY, header.frame.maxY,
            "The first row, \(first.identifier), starts under the header: \(first.frame) against \(header.frame)")
    }
}

/// The #755 test's steps: a project from the archive, and the bar and window measured.
extension AttributeMappingUITests {
    /// A video, the RaceChrono archive lined up with it, and the Classic Dash: its tachometer, gear
    /// and G plot have nothing to draw. Returns the next step's title. On the way, the bar's step
    /// with a short detail and the one with the long detail leave the window's minimum height as it
    /// was: the detail's height once became the window's, more than twice the screen's (#755).
    @MainActor
    private func makeAProjectFromTheArchiveWithClassicDash() -> XCUIElement {
        launch()
        addFixtureVideo()
        let window = app.windows.firstMatch
        let size = window.frame.size
        addTeardownBlock { @MainActor [weak self] in
            self?.resize(
                window, by: CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height))
        }
        testing("More Fixtures", "Add Fixture Data (RaceChrono Archive)")
        XCTAssertTrue(sidebarInput("session").waitForExistence(timeout: Self.timeout), "Archive not listed")
        let title = app.staticTexts["nextStep.title"]
        expect(title, toRead: "Next step: Line the data up with the clip", settled: true)
        expectTheWindowToKeep(size, "with the archive added")
        let shortStepMinimum = minimumHeight(of: window, restoringTo: size)
        expectToFitTheSmallestScreen(shortStepMinimum, "at its least height")
        // Lined up, by a hundredth of a second in the file's inspector, so the next step is past
        // lining up.
        selectFollowingData("session")
        let offset = app.textFields["sync.offset"]
        XCTAssertTrue(offset.waitForExistence(timeout: Self.timeout), "No offset in the file's inspector")
        reveal(offset)
        offset.doubleClick()
        app.typeKey("a", modifierFlags: .command)
        offset.typeText("0.01\r")
        expect(offset, toRead: "0.01", settled: true)
        menu("Video", "Apply Template", "Classic Dash")
        XCTAssertTrue(title.isThere(within: Self.timeout * 2), "No next step above the preview")
        expect(title, toRead: "Next step: Give 3 gauges their data", settled: true)
        expectTheWindowToKeep(size, "with the gauges waiting")
        XCTAssertEqual(
            minimumHeight(of: window, restoringTo: size), shortStepMinimum,
            "The long detail changed the window's minimum height")
        return title
    }

    /// #789: the RPM's column menu offers the channel that moves with the speed first, under a
    /// header that says so, ahead of the archive's other numbered channel, which runs into the
    /// thousands too; and it lists the archive's `distance` once.
    @MainActor
    private func expectTheLikeliestFirst(in entries: XCUIElementQuery) {
        let titles = entries.allElementsBoundByIndex.map(\.title)
        let header = titles.firstIndex(of: "Most Likely for RPM")
        let likely = titles.firstIndex { $0.hasPrefix("canbus_29001 — ") }
        let other = titles.firstIndex { $0.hasPrefix("canbus_94569 — ") }
        XCTAssertNotNil(header, "No likely section in \(titles)")
        if let header, let likely, let other {
            XCTAssertEqual(likely, header + 1, "The likely RPM is not first under the header: \(titles)")
            XCTAssertGreaterThan(other, likely, "The other numbered channel comes first: \(titles)")
        } else {
            XCTFail("The numbered channels are not both listed: \(titles)")
        }
        XCTAssertEqual(titles.filter { $0 == "distance" }.count, 1, "distance is listed more than once: \(titles)")
    }

    /// #789: the other numbered channel, mapped to RPM, runs past the tachometer's top for much of
    /// the session, and the tachometer's inspector says so, naming it, with Map Attributes….
    @MainActor
    private func expectAWrongPickToBeSaid() {
        let menuButton = app.menuButtons["attribute.rpm.source.menu"]
        menuButton.click()
        let wrong = menuButton.menus.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'canbus_94569 — '"))
            .firstMatch
        XCTAssertTrue(wrong.isReady(within: Self.timeout), "The other numbered channel is not listed")
        wrong.click()
        XCTAssertEqual(app.textFields["attribute.rpm.source"].value as? String, "canbus_94569")
        // Closed by its own close button, so the editor's sidebar is clear on CI's small screen.
        let window = app.windows.containing(.any, identifier: "attributes.scope").firstMatch
        window.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(sidebarObject("RPM").isReady(within: Self.timeout), "No RPM object in the sidebar")
        sidebarObject("RPM").click()
        let notice = app.descendants(matching: .any).matching(identifier: "object.offScale").firstMatch
        XCTAssertTrue(
            notice.waitForExistence(timeout: Self.timeout * 2), "The tachometer does not say it reads past its scale")
        let words = text(of: notice)
        XCTAssertTrue(words.contains("RPM from canbus_94569"), "It does not name the column: \(words)")
        XCTAssertTrue(words.contains("above its scale of 0 to 8,000"), "It does not give the scale: \(words)")
        XCTAssertTrue(app.buttons["object.offScale.mapAttributes"].exists, "No way to choose another column")
    }

    /// The bar says the channels are there under numbers, and at the window's narrowest the detail
    /// wraps instead of ending in "…", and the window is no taller for it.
    @MainActor
    private func expectTheBarToSayWhyInFull(below title: XCUIElement) {
        let detail = app.staticTexts["nextStep.detail"]
        expect(detail, toContain: "named only by the logger's numbers", settled: true)
        let window = app.windows.firstMatch
        let size = window.frame.size
        resize(window, by: CGVector(dx: -2000, dy: 0))
        XCTAssertGreaterThan(
            detail.frame.height, title.frame.height * 1.5,
            "The detail is one line at the window's narrowest, \(window.frame.width) pt: it is cut off")
        XCTAssertLessThan(
            detail.frame.height, title.frame.height * 3.5, "The detail is more than three lines: it is cut off")
        let showAllSteps = app.buttons["nextStep.showAll"]
        // Beside the buttons or, in a narrow window, above them; never under them.
        XCTAssertTrue(
            detail.frame.maxX <= showAllSteps.frame.minX || detail.frame.maxY <= showAllSteps.frame.minY,
            "The detail runs under the buttons: \(detail.frame), \(showAllSteps.frame)")
        expectTheWindowToKeep(CGSize(width: window.frame.width, height: size.height), "at the window's narrowest")
        resize(window, by: CGVector(dx: size.width - window.frame.width, dy: 0))
    }

    /// The editor window is the height it was, no taller than the screen has room for, and the
    /// transport under the preview can be clicked.
    @MainActor
    private func expectTheWindowToKeep(_ size: CGSize, _ when: String) {
        let window = app.windows.firstMatch
        XCTAssertEqual(window.frame.height, size.height, accuracy: 1, "\(when): the window's height changed")
        if let visible = NSScreen.main?.visibleFrame.height {
            XCTAssertLessThanOrEqual(window.frame.height, visible, "\(when): the window is taller than the screen")
        }
        XCTAssertTrue(app.buttons["transport.play"].isHittable, "\(when): Play cannot be clicked")
    }

    /// The least height the window can be dragged to, after which it is dragged back to `size`.
    @MainActor
    private func minimumHeight(of window: XCUIElement, restoringTo size: CGSize) -> CGFloat {
        resize(window, by: CGVector(dx: 0, dy: -2000))
        let height = window.frame.height
        resize(window, by: CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height))
        return height
    }

    /// Drags the window's bottom-right corner by `offset`; it stops at the window's minimum.
    @MainActor
    private func resize(_ window: XCUIElement, by offset: CGVector) {
        guard abs(offset.dx) > 1 || abs(offset.dy) > 1, window.exists else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(offset))
    }
}
