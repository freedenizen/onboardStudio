import XCTest

// MARK: - The Logbook at its first size

extension OnboardStudioUITestCase {
    /// What the Logbook opens at with no frame kept, which fits CI's screen: a sheet over it has to fit it too.
    static let firstLogbookSize = CGSize(width: 1000, height: 620)

    /// For `launch(extraArguments:)`: the app gives the window that size itself (`UITestSupport.logbookAppeared`). A
    /// drag of its corner does nothing where the corner is off the screen or a sheet is up (#1005).
    static let atFirstLogbookSize = [
        "-logbookFrame", "\(Int(firstLogbookSize.width))x\(Int(firstLogbookSize.height))",
    ]

    /// Waits for the Logbook, launched with `atFirstLogbookSize`, to have that size and be on the screen whole: a
    /// test that rests on the size fails here, and not later on a control that cannot be reached.
    @discardableResult @MainActor
    func expectLogbookAtFirstSize(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let window = app.windows["Logbook"]
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Logbook at launch", file: file, line: line)
        let wanted = Self.firstLogbookSize
        let screen = NSScreen.main.map { CGRect(origin: .zero, size: $0.frame.size) }
        let deadline = Date().addingTimeInterval(Self.timeout)
        var frame = window.frame
        func isThere() -> Bool {
            abs(frame.width - wanted.width) <= 1 && abs(frame.height - wanted.height) <= 1
                && screen?.contains(frame) != false
        }
        while !isThere(), Date() < deadline {
            usleep(200_000)
            frame = window.frame
        }
        XCTAssertTrue(isThere(), "The Logbook is not \(wanted) and on the screen: \(frame)", file: file, line: line)
        return window
    }

    /// Waits for the bar at the foot of the list to say what a moved line did, and expects the window to be where it
    /// was, at `frame`: the bar's words once made it 2,000 points high, with every sheet after that off the screen.
    @MainActor
    func expectTheSummaryToLeaveTheLogbook(
        at frame: CGRect, file: StaticString = #filePath, line: UInt = #line
    ) {
        let summary = app.staticTexts["logbook.circuitTiming.summary"]
        XCTAssertTrue(
            summary.waitForExistence(timeout: Self.timeout * 2), "Nothing is said of what changed", file: file,
            line: line)
        XCTAssertEqual(
            app.windows["Logbook"].frame, frame, "The bar's words changed the window", file: file, line: line)
        XCTAssertTrue(summary.isHittable, "The summary is not in view: \(summary.frame)", file: file, line: line)
    }
}
