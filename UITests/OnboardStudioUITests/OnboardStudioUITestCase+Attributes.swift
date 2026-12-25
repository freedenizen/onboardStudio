import XCTest

/// The attribute window, for every test that opens it.
extension OnboardStudioUITestCase {
    /// Waits for the attribute window, whose sidebar is how its scope is chosen.
    func expectAttributeWindow() {
        let sidebar = app.descendants(matching: .any).matching(identifier: "attributes.scope").firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: Self.timeout), "The attribute window did not open")
    }

    /// Selects a data file just added and waits until it follows the Logbook's mapping of its session (#933):
    /// what opens the attribute window opens it on the session from then on.
    func selectFollowingData(_ label: String = "racerender-basic") {
        sidebarInput(label).click()
        let follows = app.staticTexts["attributes.followsLogbook"]
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout * 2), "“\(label)” does not follow the Logbook")
    }

    /// Points the attribute window at a level or a data file (#200, #932), found by identifier.
    func chooseScope(_ label: String) {
        let identifier =
            switch label {
            case "All Sessions": "attributes.scope.global"
            case "This Car": "attributes.scope.car"
            case "This Session": "attributes.scope.session"
            case "This Video": "attributes.scope.project"
            default: "attributes.scope.input.\(label)"
            }
        let row = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No scope “\(label)” in the attribute window")
        row.click()
    }

    /// Types the column an attribute is read from. A field rather than a pop-up because a list of
    /// forty columns is not something to hunt through, and because a menu that long scrolls its
    /// items out of the accessibility tree (#195).
    func setSource(of attribute: String, to column: String) {
        let field = app.textFields["attribute.\(attribute).source"]
        XCTAssertTrue(field.waitForExistence(timeout: Self.timeout), "No source field for \(attribute)")
        reveal(field)
        field.click()
        app.typeKey("a", modifierFlags: .command)
        field.typeText(column + "\n")
    }
}
