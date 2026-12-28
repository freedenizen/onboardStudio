import XCTest

// ci-shard: 3
/// J90: the photo of a circuit in a country whose publisher wants a key of the driver's own (#942). Under UI tests
/// the publisher is an invented one, the key is kept in memory and nothing is sent.
final class AerialPhotoKeyUITests: OnboardStudioUITestCase {
    private var line: XCUIElement { app.descendants(matching: .any)["circuit.card.aerial"].firstMatch }
    private var field: XCUIElement { app.secureTextFields["settings.aerialKey.Denmark.field"] }
    private var standing: XCUIElement {
        app.descendants(matching: .any)["settings.aerialKey.Denmark.standing"].firstMatch
    }

    @MainActor
    func testAKeyIsEnteredFromTheCardCheckedAndRemoved() throws {
        // Every session counts as new: added after the photos began.
        launch(logbook: true, extraArguments: ["-fetchAerialPhotos", "YES", "-aerialSince", "1"])
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("More Fixtures", "Add Fixture Session at a Danish Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Ring Djursland"]
        XCTAssertTrue(circuit.isReady(within: Self.timeout), "No Ring Djursland under Circuits")
        circuit.click()
        XCTAssertTrue(line.isThere(within: Self.timeout), "The card says nothing of a photo")
        expect(line, toContain: "Aerial photos of Denmark need a free key of your own", settled: true)
        XCTAssertFalse(app.buttons["circuit.card.getAerial"].exists, "A photo is offered with nobody to ask")

        // The card's button opens Settings with the cursor in the country's own field.
        let enter = app.buttons["aerial.enterKey"].firstMatch
        expect(enter, toRead: "Enter Key…", settled: true)
        enter.click()
        XCTAssertTrue(field.isThere(within: Self.timeout), "No field for Denmark's key in Settings")
        expectKeyboardFocus(in: field, "The field for Denmark's key")

        // A key the publisher does not take: said beside the field, and on the card.
        field.typeText("a-refused-key\r")
        expect(standing, toContain: "This key was refused", settled: true)
        expect(line, toContain: "refused your key", settled: true)

        // Another in its place works. What was typed is not to be read anywhere.
        field.click()
        field.typeText("another-key")
        app.buttons["settings.aerialKey.Denmark.check"].click()
        expect(standing, toContain: "The key works", settled: true)
        XCTAssertFalse((field.value as? String ?? "").contains("another"), "The key can be read in its field")
        // The circuit is asked about again as soon as the key is another.
        expect(line, toContain: "GeoDanmark", settled: true)

        app.buttons["settings.aerialKey.Denmark.remove"].click()
        expect(standing, toContain: "No key is entered", settled: true)
        XCTAssertFalse(app.buttons["settings.aerialKey.Denmark.remove"].isEnabled, "Nothing is left to remove")
        // The photo stays: it was got when there was a key.
        expect(line, toContain: "GeoDanmark", settled: true)
    }
}
