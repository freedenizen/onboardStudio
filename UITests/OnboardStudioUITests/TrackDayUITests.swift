import XCTest

// ci-shard: 3
/// J37: a track day into the logbook — files and folders in, a line per file out (#346).
final class TrackDayUITests: OnboardStudioUITestCase {
    @MainActor
    func testAFolderOfSessionsIsEnteredAndReportedPerFile() throws {
        launch()
        // The Testing menu stands in for the open panel: the fixtures folder is the track day.
        // The command the journey names lives in File, with the other ways of bringing files in;
        // the hook below stands in for its open panel.
        let file = app.menuBars.menuBarItems["File"]
        XCTAssertTrue(file.isReady(within: Self.timeout), "No File menu")
        file.click()
        XCTAssertTrue(
            file.menus.menuItems["Add Files to Logbook…"].waitForExistence(timeout: Self.timeout),
            "File ▸ Add Files to Logbook… is missing")
        app.typeKey(.escape, modifierFlags: [])
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.isThere(within: Self.timeout), "No Add Track Day sheet")
        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "The import did not finish")
        let text = summary.value as? String ?? summary.label
        XCTAssertTrue(text.contains("sessions added"), text)
        XCTAssertFalse(text.hasPrefix("0 "), text)
        done.click()
        XCTAssertTrue(done.waitForNonExistence(timeout: Self.timeout))
        expectStatus(containing: "to the logbook")
    }

    /// #653: adding a folder that was in the logbook already crashed the released app, every
    /// time, and only an optimised build showed it. The nightly runs this class against a Release
    /// build for that (#675); here it holds what the second import says.
    @MainActor
    func testAFolderAddedAgainIsSaidToBeThereAlready() throws {
        launch()
        for pass in 1...2 {
            testing("Add Fixture Track Day")
            let done = app.buttons["trackday.done"]
            XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Track Day sheet, pass \(pass)")
            let summary = app.staticTexts["trackday.summary"]
            XCTAssertTrue(
                summary.waitForExistence(timeout: Self.timeout * 3), "The import did not finish, pass \(pass)")
            let text = summary.value as? String ?? summary.label
            if pass == 1 {
                XCTAssertFalse(text.hasPrefix("0 ") || text.hasPrefix("Nothing"), text)
            } else {
                // #757: "0 sessions added, 7 clips, …" read as clips added; nothing was.
                XCTAssertTrue(text.hasPrefix("Nothing new was added: "), text)
                XCTAssertTrue(text.contains("already in the logbook"), text)
            }
            done.click()
            XCTAssertTrue(done.waitForNonExistence(timeout: Self.timeout))
        }
    }

    /// #664: the sheet's button while files were read said Close, and closing left an import
    /// nobody could see whose report never came. It says Continue in Background, the Logbook
    /// says the files are being read, and the report comes back by itself.
    @MainActor
    func testFilesGoOnBeingReadInTheBackgroundAndTheReportComesBack() throws {
        // The fixtures are read in a second or two: the import waits first, so that there is a
        // reading to send away.
        launch(logbook: true, environment: ["ONBOARD_TEST_IMPORT_DELAY": "6"])
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Files sheet")
        XCTAssertEqual(done.label.isEmpty ? done.title : done.label, "Continue in Background")
        XCTAssertTrue(app.buttons["trackday.stop"].exists, "The sheet has no Stop beside Continue in Background")
        done.click()
        let show = app.buttons["logbook.import.show"]
        XCTAssertTrue(show.waitForExistence(timeout: Self.timeout), "Nothing in the Logbook says files are being read")
        XCTAssertTrue(app.staticTexts["logbook.import.line"].exists, "The Logbook's bar has no line")
        XCTAssertTrue(app.buttons["logbook.import.stop"].exists, "The Logbook's bar has no Stop")
        // #757: the list, empty while the files are read, said "No Track Days Yet".
        XCTAssertTrue(app.staticTexts["logbook.empty.filling"].exists, "The empty Logbook does not say files are read")
        XCTAssertFalse(app.staticTexts["No Track Days Yet"].exists)
        // Nobody asks for it: the report is back when the files are in.
        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "The report did not come back")
        let text = summary.value as? String ?? summary.label
        XCTAssertTrue(text.contains("sessions added"), text)
        XCTAssertFalse(show.exists, "The Logbook still says files are being read")
        XCTAssertEqual(done.label.isEmpty ? done.title : done.label, "Done")
        done.click()
        XCTAssertTrue(done.waitForNonExistence(timeout: Self.timeout))
    }

    /// #757: a day's reading could not be stopped but by quitting. Stop ends it, and the report
    /// says how far it got, and how to add the rest (#793).
    @MainActor
    func testAReadingIsStoppedAndTheReportSaysSo() throws {
        launch(logbook: true, environment: ["ONBOARD_TEST_IMPORT_DELAY": "6"])
        testing("Add Fixture Track Day")
        let stop = app.buttons["trackday.stop"]
        XCTAssertTrue(stop.isReady(within: Self.timeout), "No Stop on the Add Files sheet")
        stop.click()
        let summary = app.staticTexts["trackday.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: Self.timeout * 3), "No report after Stop")
        XCTAssertTrue(text(of: summary).hasPrefix("Stopped "), text(of: summary))
        // And how to add the rest, which only the user guide said (#793).
        XCTAssertTrue(text(of: summary).contains("Add the same files again"), text(of: summary))
        XCTAssertFalse(stop.exists, "Stop is still there with the report")
        let done = app.buttons["trackday.done"]
        XCTAssertEqual(done.label.isEmpty ? done.title : done.label, "Done")
        done.click()
        XCTAssertTrue(done.waitForNonExistence(timeout: Self.timeout))
    }

    /// #455: a file from a place the catalogue does not know used to become a circuit of its own
    /// in the sidebar, named after the file. Such sessions are gathered as "No circuit", and
    /// naming the circuit on their day names it on them.
    @MainActor
    func testSessionsWithNoCircuitAreGatheredAndTakeTheNameTheirDayIsGiven() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout))
        // A day begun without saying where: the fixtures onto it, whatever their dates.
        app.buttons["logbook.newTrackDay"].click()
        let create = app.buttons["trackday.new.create"]
        XCTAssertTrue(create.isReady(within: Self.timeout), "No New Track Day sheet")
        create.click()
        let title = app.staticTexts["trackday.header.title"]
        XCTAssertTrue(title.isThere(within: Self.timeout), "No day header")
        expect(title, toRead: "Track day")
        testing("Add Fixture Sessions to Selected Day")
        finishAddingToDay(.thisDay)

        // One entry for the sessions that name no circuit, and none called after a file.
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        XCTAssertTrue(sidebar.staticTexts["No circuit"].waitForExistence(timeout: Self.timeout), "No “No circuit”")
        for file in ["generic", "harrys", "coaching-laps", "racerender-basic", "activity"] {
            XCTAssertFalse(sidebar.staticTexts[file].exists, "A circuit is named after the file \(file)")
        }
        XCTAssertTrue(sidebar.staticTexts["Sonoma Raceway"].exists, "A recognised circuit is still listed")

        // The day is named in its header; the catalogue does not know the place, so as typed.
        let field = app.textFields["trackday.header.circuit"]
        XCTAssertTrue(field.isReady(within: Self.timeout), "The day's header has no Circuit field")
        field.click()
        field.typeText("Stadium")
        let asTyped = app.descendants(matching: .any).matching(identifier: "trackday.header.useTyped").firstMatch
        XCTAssertTrue(asTyped.isReady(within: Self.timeout), "No way to keep the name as typed")
        asTyped.click()

        // The day, its sessions and the sidebar follow; the sessions that said where they were stay.
        expect(title, toRead: "Stadium")
        XCTAssertTrue(sidebar.staticTexts["Stadium"].isThere(within: Self.timeout), "No Stadium circuit")
        XCTAssertTrue(sidebar.staticTexts["No circuit"].waitForNonExistence(timeout: Self.timeout))
        XCTAssertTrue(sidebar.staticTexts["Sonoma Raceway"].exists, "A recognised session changed circuit")
        let day = "\(Date().formatted(date: .abbreviated, time: .omitted)) · Stadium"
        XCTAssertTrue(
            app.staticTexts["logbook.day.\(day)"].waitForExistence(timeout: Self.timeout),
            "The day lost its place in the sidebar when it was named")
        XCTAssertTrue(app.staticTexts["trackday.header.circuit.chosen"].exists, "The header does not show the choice")
    }

    /// #1055: ⌘Z with the keyboard in a day's Car or Driver took the day's back, and the field went on showing the new
    /// one, which leaving it for the other field or for the sidebar wrote again.
    @MainActor
    func testUndoHoldsInADaysCarAndDriver() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        app.buttons["logbook.newTrackDay"].click()
        let newCar = app.textFields["trackday.new.car"]
        XCTAssertTrue(newCar.isReady(within: Self.timeout), "No New Track Day sheet")
        typeOver(newCar, "Miata", "The new day's car")
        app.buttons["trackday.new.create"].click()
        let car = app.textFields["trackday.header.car"]
        let driver = app.textFields["trackday.header.driver"]
        XCTAssertTrue(car.isReady(within: Self.timeout), "No day header")
        expect(car, toRead: "Miata", settled: true)

        typeOver(car, "Roadster", "Car")
        car.typeText("\n")
        expectEditMenu(undo: "Undo Change Car", redo: "Redo", "After Return in Car")
        expectKeyboardFocus(in: car, "Car, after Return,")
        app.typeKey("z", modifierFlags: .command)
        expect(car, toRead: "Miata", settled: true)
        expectEditMenu(undo: "Undo New Track Day", redo: "Redo Change Car", "After ⌘Z in Car")
        driver.click()
        expectKeyboardFocus(in: driver, "Driver")
        // Nothing is written again, or Redo would have gone.
        expectEditMenu(undo: "Undo New Track Day", redo: "Redo Change Car", "With Car left for Driver")
        expect(car, toRead: "Miata")

        typeOver(driver, "Sam", "Driver")
        driver.typeText("\n")
        expectEditMenu(undo: "Undo Change Driver", redo: "Redo", "After Return in Driver")
        typeOver(driver, "Kim", "Driver")
        driver.typeText("\n")
        undoInLogbook("Change Driver")
        expect(driver, toRead: "Sam", settled: true)
        expectEditMenu(undo: "Undo Change Driver", redo: "Redo Change Driver", "After Undo in Driver")

        // Left for the sidebar, and the day chosen again: its header is a new one, read from the Logbook.
        app.staticTexts["logbook.scope.all"].click()
        XCTAssertTrue(driver.waitForNonExistence(timeout: Self.timeout), "The day's header stayed for All Sessions")
        expectEditMenu(undo: "Undo Change Driver", redo: "Redo Change Driver", "With the day left")
        let day = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'logbook.day.'")).firstMatch
        XCTAssertTrue(day.isReady(within: Self.timeout), "The day is not in the sidebar")
        day.click()
        XCTAssertTrue(driver.isReady(within: Self.timeout), "No day header")
        expect(driver, toRead: "Sam", settled: true)
        expect(car, toRead: "Miata")
    }
}
