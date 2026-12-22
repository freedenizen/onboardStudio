import XCTest

// ci-shard: 3
/// J86: a circuit's aerial photo, fetched when a session there is added, named on its card and laid under
/// Replay's road (#918). Under UI tests an invented picture comes back and nothing is sent.
final class AerialPhotoUITests: OnboardStudioUITestCase {
    private var line: XCUIElement { app.descendants(matching: .any)["circuit.card.aerial"].firstMatch }

    /// The fixture session at Thunderhill entered in the Logbook, and that circuit's card on show.
    @MainActor
    private func showThunderhill(_ arguments: [String]) {
        launch(logbook: true, extraArguments: arguments)
        XCTAssertTrue(app.windows["Logbook"].waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        testing("Add Fixture Session at a Circuit")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Thunderhill Raceway Park"]
        XCTAssertTrue(circuit.waitForExistence(timeout: Self.timeout), "No Thunderhill under Circuits")
        circuit.click()
        XCTAssertTrue(app.staticTexts["circuit.card.title"].waitForExistence(timeout: Self.timeout), "No card")
    }

    @MainActor
    func testANewCircuitsPhotoIsFetchedAndIsReplaysGround() throws {
        // Every session counts as new: added after the photos began.
        showThunderhill(["-fetchAerialPhotos", "YES", "-aerialSince", "1"])
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout * 2), "The card says nothing of a photo")
        expect(line, toContain: "Aerial photo: USGS NAIP, 2022")
        XCTAssertFalse(app.buttons["circuit.card.getAerial"].exists, "A photo is offered that is already there")

        let table = app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
        let rowTypes = NSPredicate(
            format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
            XCUIElement.ElementType.outlineRow.rawValue)
        let row = table.descendants(matching: .any).matching(rowTypes).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: Self.timeout), "No session listed")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        toolbarMenu("logbook.more", "Replay…")
        XCTAssertTrue(app.windows["Replay"].waitForExistence(timeout: Self.timeout), "No Replay window")

        // On show to begin with, with whose it is; the toolbar's switch takes both away and back.
        let credit = app.staticTexts["replay.photoCredit"]
        XCTAssertTrue(credit.waitForExistence(timeout: Self.timeout * 3), "The photo is not Replay's ground")
        expect(credit, toContain: "USGS NAIP, 2022")
        let photo = app.descendants(matching: .any).matching(identifier: "replay.photo").firstMatch
        XCTAssertTrue(photo.exists && photo.isEnabled, "No switch for the photo")
        expect(photo, isBeside: app.menuButtons["replay.rate"], "Aerial Photo")
        photo.click()
        XCTAssertTrue(credit.waitForNonExistence(timeout: Self.timeout), "The photo is still on show")
        photo.click()
        XCTAssertTrue(credit.waitForExistence(timeout: Self.timeout), "The photo did not come back")
    }

    /// With the setting off nothing is fetched, and the card's button gets the photo all the same.
    @MainActor
    func testAPhotoIsFetchedByHandWithTheSettingOff() throws {
        showThunderhill(["-aerialSince", "1"])
        let get = app.buttons["circuit.card.getAerial"]
        XCTAssertTrue(get.waitForExistence(timeout: Self.timeout), "No Get Aerial Photo")
        XCTAssertFalse(line.exists, "A photo was fetched with the setting off")
        get.click()
        XCTAssertTrue(line.waitForExistence(timeout: Self.timeout * 2), "No photo came")
        expect(line, toContain: "Aerial photo: USGS NAIP, 2022")
        XCTAssertTrue(get.waitForNonExistence(timeout: Self.timeout), "The button stayed")
    }
}
