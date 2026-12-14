import XCTest

// ci-shard: 5
/// J38: a project made from a session is called after the session, as the Logbook lists it, and
/// the time it began (#759), until it is saved (#481) — not "Untitled" — a second one from the
/// same session is numbered, and a saved one is called by its file.
final class SessionProjectNameUITests: OnboardStudioUITestCase {
    @MainActor
    func testASessionsProjectIsCalledAfterItUntilItIsSaved() throws {
        launch(logbook: true)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let row = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue)
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No sessions listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(sessionNewProject.waitForExistence(timeout: Self.timeout), "No detail for the session")

        // The toolbar's menus are still named for what they do. The import and the choice of a
        // session have each made SwiftUI rebuild one of them, and a rebuilt menu used to be read
        // by its symbol: "Share" and "doc.badge.plus" (#691).
        expectMenu("logbook.transfer", isNamed: "Export or Import")
        expectMenu("logbook.newProject", isNamed: "New Project")

        // The name the Logbook gives the session, from the heading of the toolbar's New Project.
        let newProject = app.menuButtons["logbook.newProject"]
        newProject.click()
        let heading = newProject.menus.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'From '")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: Self.timeout), "The menu does not name the session")
        let name = String(heading.title.dropFirst("From ".count))
        app.typeKey(.escape, modifierFlags: [])

        pressSplitButton(sessionNewProject)
        // With the time the session began (#759), so two sessions of one day make two names.
        let first = app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "\(name), ")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: Self.timeout), "No project called “\(name), <time>”")
        let projectName = first.title
        XCTAssertTrue(
            projectName.dropFirst(name.count + 2).contains(where: \.isNumber),
            "The project's name does not end in a time: \(projectName)")
        XCTAssertFalse(projectName.contains(":"), "A colon cannot stand in a file's name: \(projectName)")
        XCTAssertFalse(app.windows["Untitled"].exists, "The project is still Untitled")
        // Its data file is the session's own: the project says nothing of its being in the logbook,
        // which is for a file added by hand (#869).
        // Once the file is read, its laps in the sidebar, the status line has said what it will. The
        // row is one static text, its words in its value or its label.
        let read = app.staticTexts.matching(
            NSPredicate(
                format:
                    "identifier BEGINSWITH 'input.' AND (value CONTAINS ' channels, ' OR label CONTAINS ' channels, ')")
        ).firstMatch
        if !read.waitForExistence(timeout: Self.timeout * 2) {
            let row = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'input.'")).firstMatch
            let words = XCTAttachment(string: "value: \(row.value ?? "nil")\nlabel: \(row.label)")
            words.name = "The data file's row"
            words.lifetime = .keepAlways
            add(words)
            XCTFail("The session's data file was never read")
        }
        let said = "\(statusLine.value ?? "") \(statusLine.label)"
        XCTAssertFalse(
            said.localizedCaseInsensitiveContains("already in the logbook"),
            "A project made from a session says its file is already in the logbook: \(said)")

        // Another from the same session is numbered, as a second Untitled is.
        menu("Window", "Logbook")
        pressSplitButton(sessionNewProject)
        let second = app.windows["\(projectName) 2"]
        XCTAssertTrue(second.waitForExistence(timeout: Self.timeout), "No project called “\(projectName) 2”")

        // Saved, it is called by its file.
        second.click()
        testing("Save Project as Scratch File")
        let saved = app.windows.matching(NSPredicate(format: "title BEGINSWITH 'Saved Track Day'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: Self.timeout), "Saved, the project is not called by its file")
        XCTAssertTrue(second.waitForNonExistence(timeout: Self.timeout), "Saved, it kept the session's name")
        XCTAssertTrue(app.windows[projectName].exists, "The first project lost its name")
    }
}
