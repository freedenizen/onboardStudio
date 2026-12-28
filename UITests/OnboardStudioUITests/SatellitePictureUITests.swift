import XCTest

// ci-shard: 1
/// J91: the edges of a circuit nobody has an open photo of, measured on a satellite picture on the driver's own account
/// (#942). Under UI tests the company is an invented one, the key is kept in memory and nothing is sent.
final class SatellitePictureUITests: OnboardStudioUITestCase {
    @MainActor private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    func testEdgesAreMeasuredOnAPictureThatIsNotKept() throws {
        launch(logbook: true, extraArguments: ["-fetchAerialPhotos", "YES", "-aerialSince", "1"])
        XCTAssertTrue(app.windows["Logbook"].isThere(within: Self.timeout), "No Logbook at launch")
        testing("More Fixtures", "Add Fixture Session With No Open Photo")
        XCTAssertTrue(
            app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3), "No import report")
        app.buttons["trackday.done"].click()
        let sidebar = app.descendants(matching: .any).matching(identifier: "logbook.sidebar").firstMatch
        let circuit = sidebar.staticTexts["Kirkistown Circuit"]
        XCTAssertTrue(circuit.isReady(within: Self.timeout), "No Kirkistown under Circuits")
        circuit.click()
        let line = element("circuit.card.aerial")
        XCTAssertTrue(line.isThere(within: Self.timeout), "The card says nothing of a photo")
        expect(line, toContain: "No open aerial photos for this country (United Kingdom)", settled: true)

        // With no key the sheet says what could be done, and its button opens Settings at the first company's field.
        app.buttons["circuit.card.trackEdges"].click()
        let offer = element("edges.noPhoto")
        XCTAssertTrue(offer.isThere(within: Self.timeout * 2), "Track Edges… says nothing of a picture")
        expect(offer, toContain: "with a key of your own", settled: true)
        XCTAssertFalse(app.buttons["edges.getPicture"].exists, "A picture is offered with nobody to ask")
        app.sheets.firstMatch.buttons["aerial.enterKey"].firstMatch.click()
        let field = app.secureTextFields["settings.aerialKey.Mapbox.field"]
        XCTAssertTrue(field.isThere(within: Self.timeout), "No field for Mapbox's key in Settings")
        expectKeyboardFocus(in: field, "The field for Mapbox's key")

        // An account that has had its share is told from a key that is wrong.
        field.typeText("a-spent-key\r")
        let standing = element("settings.aerialKey.Mapbox.standing")
        expect(standing, toContain: "no requests left", settled: true)
        field.click()
        field.typeText("another-key")
        app.buttons["settings.aerialKey.Mapbox.check"].click()
        expect(standing, toContain: "The key works", settled: true)

        // The picture comes when it is asked for, the edges are measured on it and the credit is beside it.
        app.typeKey("w", modifierFlags: .command)
        expect(offer, toContain: "The picture is not kept", settled: true)
        app.buttons["edges.getPicture"].click()
        let count = app.staticTexts["edges.count"]
        XCTAssertTrue(count.isThere(within: Self.timeout * 3), "The sheet did not get to the edges")
        expect(count, toRead: "3 stretches to check", settled: true)
        for credit in ["© Mapbox", "© OpenStreetMap", "© Maxar"] {
            XCTAssertTrue(app.links[credit].exists, "\(credit) is not beside the picture")
        }
        let logo = element("edges.logo")
        XCTAssertTrue(logo.exists, "Mapbox's logo is not on the picture")
        XCTAssertEqual(logo.label, "Mapbox")
        XCTAssertEqual(logo.frame.height, 20, accuracy: 1, "The logo is not of its own size")
        app.buttons["edges.cancel"].click()

        // The edges are the circuit's. The picture has gone: the card has none, and the sheet would ask again.
        expect(element("circuit.card.edges"), toContain: "3 stretches to check")
        expect(line, toContain: "It is not kept", settled: true)
        app.buttons["circuit.card.trackEdges"].click()
        XCTAssertTrue(
            app.buttons["edges.getPicture"].waitForExistence(timeout: Self.timeout * 2), "The picture was kept")
        app.buttons["edges.cancel"].click()
    }

    /// Both companies' logos are in the app that was built. The journey shows Mapbox's alone, and an image that is not
    /// there is one the app shows nothing for.
    @MainActor
    func testTheAppHasBothCompaniesLogos() throws {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "OnboardStudio.app")
        let bundle = try XCTUnwrap(Bundle(url: app), "No app beside the test runner at \(app.path)")
        for (name, width) in [("MapboxLogo", 80.47), ("MapTilerLogo", 67.0)] {
            let logo = try XCTUnwrap(bundle.image(forResource: name), "\(name) is not in the app")
            XCTAssertEqual(logo.size.width / logo.size.height, width / 20, accuracy: 0.03, "\(name) is stretched")
        }
    }
}
