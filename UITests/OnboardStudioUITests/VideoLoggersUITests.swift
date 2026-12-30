import XCTest

// ci-shard: 3
/// J106: a video's second logger lies beside the first as its session has the two lined up in the Logbook, or in the
/// video's own way (#936).
final class VideoLoggersUITests: OnboardStudioUITestCase {
    private static let (theLogbooks, itsOwn) = ("As in the Logbook", "This Video’s Own")
    private var source: XCUIElement { app.popUpButtons["sync.loggerSource"] }
    private var words: XCUIElement { app.staticTexts["sync.loggerSource.words"] }
    private var ecu: XCUIElement { sidebarInput("line-up-ecu") }
    /// The window whose inspector shows the second file. Another video's, behind it, shows its first file, which has a
    /// start position of its own.
    private var video: XCUIElement {
        projectWindows.containing(.popUpButton, identifier: "sync.loggerSource").firstMatch
    }
    private var startPosition: XCUIElement { video.textFields["sync.startPosition"] }

    /// The video's window in front of the Logbook's and the first video's.
    @MainActor
    private func bringTheVideoForward() {
        repeatUntil(source, matches: NSPredicate(format: "hittable == true"), "The video is not in front") {
            app.typeKey("`", modifierFlags: .command)
        }
    }

    /// New Video brings the lined-up file along, and what the Logbook says of it later reaches the video, as does Undo
    /// there.
    @MainActor
    func testANewVideoHasTheSessionsLoggerAndFollowsIt() throws {
        openSessionWithALogger(loggerFile: ".line-up/\(Self.ecuFile)", answer: nil)
        menu("Session", "Add Logger File…")
        expectLineUp(says: "Lined up by RPM")
        XCTAssertTrue(sessionNewProject.isReady(within: Self.timeout), "No New Video in the detail")
        pressSplitButton(sessionNewProject)
        XCTAssertTrue(ecu.isReady(within: Self.timeout * 2), "The new video does not have the second file")
        ecu.click()
        expect(source, isNamedOnce: "Line-Up")
        expect(source, toRead: Self.theLogbooks)
        expect(words, toContain: "by RPM", settled: true)
        XCTAssertTrue(video.exists, "The new video's window is not found")
        XCTAssertFalse(startPosition.exists, "It can be moved from under the Logbook")

        let there = app.buttons["sync.loggerInLogbook"]
        reveal(there)
        there.click()
        lineUpWith("By Throttle")
        expectLineUp(says: "Lined up by Throttle")
        bringTheVideoForward()
        expect(words, toContain: "by Throttle", settled: true)

        menu("Window", "Logbook")
        undoInLogbook("Line Up \(Self.ecuFile)")
        expectLineUp(says: "Lined up by RPM")
        bringTheVideoForward()
        expect(words, toContain: "by RPM", settled: true)
    }

    /// Its own begins where it was, can be changed, and goes back: each a step of Undo.
    @MainActor
    func testAVideoCanHaveItsOwnLineUpAndGoBack() throws {
        launch()
        testing("More Fixtures", "Add Fixture Data Pair to Line Up")
        XCTAssertTrue(sidebarInput("line-up-logger").isThere(within: Self.timeout), "First file not listed")
        answerWhoseFile(Self.ecuFile, with: "This Session")
        XCTAssertTrue(ecu.isReady(within: Self.timeout), "Second file not listed")
        ecu.click()
        expect(source, toRead: Self.theLogbooks)
        expect(words, toContain: "by RPM", settled: true)

        choosePopUpItem(Self.itsOwn, in: source)
        expect(words, toContain: "Where this video puts it", settled: true)
        XCTAssertTrue(startPosition.waitForExistence(timeout: Self.timeout), "It cannot be moved here")
        XCTAssertFalse(app.buttons["sync.loggerInLogbook"].exists, "It is still the Logbook's to change")

        menu("Edit", "Undo Use This Video’s Own Line-Up")
        expect(source, toRead: Self.theLogbooks, settled: true)
        expect(words, toContain: "by RPM", settled: true)
        choosePopUpItem(Self.itsOwn, in: source)
        expect(source, toRead: Self.itsOwn, settled: true)
        choosePopUpItem(Self.theLogbooks, in: source)
        expect(words, toContain: "by RPM", settled: true)
        menu("Edit", "Undo Use the Logbook’s Line-Up")
        expect(source, toRead: Self.itsOwn, settled: true)
    }
}
