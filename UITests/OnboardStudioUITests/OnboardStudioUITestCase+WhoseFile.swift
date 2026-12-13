import XCTest

extension OnboardStudioUITestCase {
    /// The pop-up that says whose a data file is, on the sheet a project asks with when a data file
    /// the Logbook does not know is added to it after its first (#841). `file` is the file's name.
    func whoseFileAnswer(_ file: String) -> XCUIElement { app.popUpButtons["whoseFile.answer.\(file)"] }

    /// Answers the sheet for `file` — "This Session", "New Session", "Another Session in the
    /// Logbook" or "Don’t Add" — and adds the files.
    func answerWhoseFile(_ file: String, with answer: String) {
        let popUp = whoseFileAnswer(file)
        XCTAssertTrue(popUp.waitForExistence(timeout: Self.timeout), "Not asked whose \(file) is")
        if (popUp.value as? String) != answer {
            popUp.click()
            var entry = popUp.menus.menuItems[answer]
            if !entry.waitForExistence(timeout: 2) {
                // A pop-up inside a sheet opens its menu as a window of its own.
                entry = app.menuItems[answer]
            }
            XCTAssertTrue(entry.waitForExistence(timeout: Self.timeout), "No answer “\(answer)” for \(file)")
            entry.click()
        }
        let add = app.buttons["whoseFile.add"]
        XCTAssertTrue(add.waitForExistence(timeout: Self.timeout), "No Add button on the sheet")
        add.click()
        XCTAssertTrue(popUp.waitForNonExistence(timeout: Self.timeout), "The sheet did not close")
    }
}
