import XCTest

// MARK: - The editor at its least size while its data is read

extension OnboardStudioUITestCase {
    /// Drags `window`'s bottom-right corner as far up and to the left as it goes, which leaves the
    /// window at its least size, and drags it back when the test ends: window frames are kept in
    /// the real preferences (`.claude/rules/uitests.md`). On CI's 1024 × 768 screen the editor
    /// is not far from this size to begin with.
    @MainActor
    func holdAtItsSmallest(_ window: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No window to make small", file: file, line: line)
        let size = window.frame.size
        drag(cornerOf: window, by: CGVector(dx: -2_000, dy: -2_000))
        expectToFitTheSmallestScreen(window.frame.height, "at its least size", file: file, line: line)
        addTeardownBlock { @MainActor [self] in
            guard window.exists else { return }
            drag(
                cornerOf: window,
                by: CGVector(dx: size.width - window.frame.width, dy: size.height - window.frame.height))
        }
    }

    /// What CI's 1024 × 768 screen leaves a window between the menu bar and the Dock.
    private static let smallestScreen: CGFloat = 674

    /// `height` is one a window can have on CI's screen, asked on any screen: a developer's is taller, and a window too
    /// tall for CI's was first seen there (#935). For a window at its least size only: one that was opened or brought
    /// back has the size it was given, which on a taller screen is more.
    @MainActor
    func expectToFitTheSmallestScreen(
        _ height: CGFloat, _ when: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertLessThanOrEqual(
            height, Self.smallestScreen, "\(when): the window is taller than a 768-point screen has room for",
            file: file, line: line)
    }

    /// Waits for every data file being read to have been read, then for the layout that follows
    /// to settle, and expects the app still running and `window` still on the screen. On CI the
    /// window left the screen once a file had been read, and the app then stopped on AppKit's
    /// "more Update Constraints in Window passes than there are views" (#877).
    @MainActor
    func expectStillOnScreen(
        _ window: XCUIElement, after when: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let reading = app.descendants(matching: .any).matching(identifier: "status.reading").firstMatch
        XCTAssertTrue(
            reading.waitForNonExistence(timeout: Self.timeout * 2), "\(when): still reading", file: file, line: line)
        sleep(5)  // on CI the window was gone at once, and the app stopped some seconds later
        XCTAssertEqual(app.state, .runningForeground, "\(when): the app is no longer running", file: file, line: line)
        XCTAssertTrue(window.exists, "\(when): the window is gone", file: file, line: line)
        XCTAssertTrue(
            window.buttons[XCUIIdentifierCloseWindow].isHittable,
            "\(when): the window \(window.frame) has left the screen", file: file, line: line)
    }

    @MainActor
    private func drag(cornerOf window: XCUIElement, by change: CGVector) {
        guard window.exists, abs(change.dx) > 1 || abs(change.dy) > 1 else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(change))
    }
}
