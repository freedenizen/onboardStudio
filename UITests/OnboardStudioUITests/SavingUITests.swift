import XCTest

// ci-shard: 3
/// J32: try an edit and walk away from it; the project file changes only when you save (#300).
final class SavingUITests: OnboardStudioUITestCase {
    /// Closing asks, and Don't Save leaves the file as it was, however long the edit sat there.
    @MainActor
    func testEditsAreNotWrittenUntilSaved() throws {
        let window = openFixtureAndHideSpeed()
        sleep(8)  // longer than the autosave delay: autosaving in place would have written it by now
        app.typeKey("w", modifierFlags: .command)
        let dontSave = window.sheets.buttons["Don’t Save"]  // AppKit's title has a typographic apostrophe
        XCTAssertTrue(dontSave.waitForExistence(timeout: Self.timeout), "Closing an edited project asks to save it")
        dontSave.click()
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout))
        testing("Open Fixture Project")
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout))
        XCTAssertTrue(app.buttons["Hide Speed"].waitForExistence(timeout: Self.timeout), "The file was left as saved")
    }

    /// The edits are kept aside all the same: after a crash the project comes back with them,
    /// still unsaved.
    @MainActor
    func testUnsavedEditsSurviveACrash() throws {
        openFixtureAndHideSpeed(restoresState: true)
        sleep(8)  // let the autosave write them aside
        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        kill.arguments = ["-9", "-x", "OnboardStudio"]
        try kill.run()
        kill.waitUntilExit()
        launch(restoresState: true)
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "The project reopens after the crash")
        XCTAssertTrue(app.buttons["Show Speed"].waitForExistence(timeout: Self.timeout), "The edit came back")
    }

    /// A reopened project comes back with its playhead where it was left (#820), and moving the
    /// playhead is no edit: the window closes without asking to save, before and after.
    @MainActor
    func testAReopenedProjectsPlayheadIsWhereItWasLeft() throws {
        launch()
        let window = openFixtureWithPlayheadMoved()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Moving the playhead marked it edited")
        testing("Open Fixture Project")
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: Self.movedTime)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: Self.timeout), "Putting the playhead back marked it edited")
    }

    /// The same across a quit and a launch: kept by `-keepPlayheads YES`, as the place a user left
    /// is kept; without it, a launch under the tests starts at the beginning, whatever the launch
    /// before left (a store of the tests' own, emptied at launch). Every launch opens the one copy
    /// of the fixture, which `ONBOARD_TEST_SCRATCH` names.
    @MainActor
    func testThePlayheadIsKeptAcrossAQuitAndOnlyWithinTheTests() throws {
        let scratch = ["ONBOARD_TEST_SCRATCH": "playhead-\(UUID().uuidString)"]
        launch(environment: scratch)
        _ = openFixtureWithPlayheadMoved()
        quit()

        launch(extraArguments: ["-keepPlayheads", "YES"], environment: scratch)
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: Self.movedTime)
        quit()

        launch(environment: scratch)
        testing("Open Fixture Project")
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        expect(Self.playhead(in: window), toRead: "0:00.00")
    }

    /// Three frames in, at 30 frames a second.
    private static let movedTime = "0:00.10"

    /// The fixture's own clock: the blank project a launch opens has one too.
    private static func playhead(in window: XCUIElement) -> XCUIElement {
        window.staticTexts["transport.time"]
    }

    /// ⌘Q, which quits at once: nothing is edited, so nothing asks to be saved.
    @MainActor
    private func quit() {
        app.typeKey("q", modifierFlags: .command)
        let quit = app.wait(for: .notRunning, timeout: Self.timeout)
        XCTAssertTrue(quit, "Quitting asked something: a project was edited")
    }

    /// The fixture project with its playhead moved three frames on, and time to remember it.
    @MainActor
    private func openFixtureWithPlayheadMoved() -> XCUIElement {
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        let playhead = Self.playhead(in: window)
        expect(playhead, toRead: "0:00.00")
        for _ in 0..<3 { window.buttons["transport.stepForward"].click() }
        expect(playhead, toRead: Self.movedTime)
        sleep(2)  // remembered half a second after the playhead rests
        return window
    }

    @MainActor
    @discardableResult
    private func openFixtureAndHideSpeed(restoresState: Bool = false) -> XCUIElement {
        launch(restoresState: restoresState)
        testing("Open Fixture Project")
        let window = app.windows["slice.onboardproj"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "Fixture project window")
        XCTAssertTrue(sidebarObject("Speed").waitForExistence(timeout: Self.timeout))
        app.buttons["Hide Speed"].click()
        XCTAssertTrue(app.buttons["Show Speed"].waitForExistence(timeout: Self.timeout))
        return window
    }
}
