import XCTest

// ci-shard: 4
/// J93: a video's data is mapped where its session is, in the Logbook, and a video from before that is asked
/// (#933). The columns typed here are in no file: what is tested is whose mapping is in force.
final class VideoMappingUITests: OnboardStudioUITestCase {
    private var throttle: XCUIElement { app.staticTexts["attribute.throttle"] }
    private var throttleSource: XCUIElement { app.textFields["attribute.throttle.source"] }
    private var explanation: XCUIElement { app.staticTexts["attributes.explanation"] }
    private var offer: XCUIElement { app.buttons["attributes.followLogbook"] }
    private var follows: XCUIElement { app.staticTexts["attributes.followsLogbook"] }

    /// Adds the fixture, which becomes a session with no car, and maps its throttle there from the video.
    @MainActor
    private func mapTheThrottleFromTheVideo() {
        launch()
        addFixtureData()
        selectFollowingData()
        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: "This session only")
        setSource(of: "throttle", to: "wired_9")
        expect(throttle, toContain: "wired_9")
    }

    /// The Edit menu's `item`, by looking: it is closed again.
    @MainActor
    private func expectEditMenu(toHave item: String) {
        let bar = app.menuBars.menuBarItems["Edit"]
        bar.click()
        XCTAssertTrue(bar.menus.menuItems[item].waitForExistence(timeout: Self.timeout), "No Edit ▸ \(item)")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// The question, which is a sheet of the window it is asked in, answered.
    @MainActor
    private func answer(_ button: String) {
        let choice = app.sheets.buttons[button].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: Self.timeout), "No “\(button)” in the question")
        choice.click()
        XCTAssertTrue(choice.waitForNonExistence(timeout: Self.timeout), "The question is still there")
    }

    /// Mapped from the video, it is the session's, and the video has no level of its own. Undo in the window
    /// takes it back, and is not the video's Undo.
    @MainActor
    func testAVideoIsMappedOnItsSession() throws {
        mapTheThrottleFromTheVideo()
        for level in ["project", "input.racerender-basic"] {
            XCTAssertFalse(
                app.descendants(matching: .any).matching(identifier: "attributes.scope.\(level)").firstMatch.exists,
                "A video that follows the Logbook has a level of its own")
        }
        expect(statusLine, toContain: "Throttle")
        expectEditMenu(toHave: "Undo Change Attribute Mapping")
        // The editor to the front: its last step is the file.
        app.typeKey("`", modifierFlags: .command)
        expectEditMenu(toHave: "Undo Add Data")
        menu("Window", "Attributes")
        menu("Edit", "Undo Change Attribute Mapping")
        expect(throttleSource, toRead: "")
    }

    /// A video an earlier version saved keeps its mapping until asked, and Undo gives it back.
    @MainActor
    func testAnEarlierVideoFollowsWhenItsDriverSaysSo() throws {
        mapTheThrottleFromTheVideo()
        app.windows["attributes"].buttons[XCUIIdentifierCloseWindow].click()
        testing("More Fixtures", "Reopen as an Earlier Version Saved It")
        XCTAssertTrue(app.windows["Earlier Track Day"].waitForExistence(timeout: Self.timeout * 2), "Not reopened")
        XCTAssertTrue(sidebarInput("racerender-basic").waitForExistence(timeout: Self.timeout), "Data not listed")
        sidebarInput("racerender-basic").click()
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout * 2), "No offer to follow the Logbook")
        XCTAssertFalse(follows.exists, "It follows unasked")

        app.typeKey("a", modifierFlags: [.command, .option])
        expectAttributeWindow()
        expect(explanation, toContain: "This file only")
        XCTAssertFalse(text(of: throttle).contains("wired_9"), "The session's mapping reached it")
        let follow = app.buttons["attributes.window.followLogbook"]
        XCTAssertTrue(follow.waitForExistence(timeout: Self.timeout), "No offer above the rows")
        follow.click()
        answer("Cancel")
        expect(explanation, toContain: "This file only")
        follow.click()
        answer("Use the Logbook's")
        expect(explanation, toContain: "This session only")
        expect(throttle, toContain: "wired_9")

        app.typeKey("`", modifierFlags: .command)
        XCTAssertTrue(follows.waitForExistence(timeout: Self.timeout), "The inspector does not say it follows")
        menu("Edit", "Undo Follow the Logbook's Mapping")
        XCTAssertTrue(offer.waitForExistence(timeout: Self.timeout), "Undo did not give the video its own back")
    }
}
