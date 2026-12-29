import XCTest

// ci-shard: 5
/// J105: a session's second logger's file is lined up by hand, by an offset that is typed or nudged while a channel of
/// each file is drawn over the other (#936).
final class LoggerByHandUITests: OnboardStudioUITestCase {
    /// The session with the ECU's file lined up by itself, and the sheet open on it.
    @MainActor
    private func openSheet() -> XCUIElement {
        openSessionWithALogger(loggerFile: ".line-up/\(Self.ecuFile)", answer: "This Session")
        expectLineUp(says: "Lined up by RPM")
        lineUpWith("Line Up by Hand…")
        let offset = app.textFields["loggerByHand.offset"]
        XCTAssertTrue(offset.waitForExistence(timeout: Self.timeout), "No sheet, or it did not read the files")
        return offset
    }

    /// Waits until the sheet's words under `identifier` have `words` in them.
    @MainActor
    private func expect(_ identifier: String, says words: String) {
        let text = app.staticTexts[identifier]
        let says = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", words, words), object: text)
        XCTAssertEqual(
            XCTWaiter().wait(for: [says], timeout: Self.timeout), .completed,
            "Not “\(words)”: \(text.label) \(text.value ?? "")")
    }

    @MainActor
    private func type(_ seconds: String, into offset: XCUIElement) {
        offset.click()
        expectKeyboardFocus(in: offset, "The offset")
        app.typeKey("a", modifierFlags: .command)
        // Neither Return nor Tab: the sheet is to follow what is typed (#936).
        app.typeText(seconds)
    }

    @MainActor
    func testAFileIsLinedUpByHand() throws {
        let offset = openSheet()
        // It opens where the file lies.
        expect("loggerByHand.place", says: "begins 17.")
        expect("loggerByHand.match", says: "RPM matches")
        let chart = app.descendants(matching: .any).matching(identifier: "loggerByHand.chart").firstMatch
        XCTAssertTrue(chart.exists, "Nothing is drawn")

        type("20", into: offset)
        expect("loggerByHand.place", says: "begins 20.00 s after")
        app.buttons["loggerByHand.nudge.-1.0"].click()
        expect("loggerByHand.place", says: "begins 19.00 s after")
        app.buttons["loggerByHand.nudge.0.1"].click()
        expect("loggerByHand.place", says: "begins 19.10 s after")

        app.buttons["loggerByHand.done"].click()
        XCTAssertTrue(offset.waitForNonExistence(timeout: Self.timeout), "The sheet did not close")
        expectLineUp(says: "Lined up by hand")
        undoInLogbook("Line Up \(Self.ecuFile)")
        expectLineUp(says: "Lined up by RPM")
    }

    @MainActor
    func testAnOffsetOutsideTheSessionIsNotTakenAndCancelChangesNothing() throws {
        let offset = openSheet()
        expect(offset, isNamedOnce: "Offset in Seconds")
        type("5000", into: offset)
        expect("loggerByHand.place", says: "begins after the session has ended")
        XCTAssertFalse(app.buttons["loggerByHand.done"].isEnabled, "It would be lined up where nothing is read")
        app.buttons["loggerByHand.cancel"].click()
        XCTAssertTrue(offset.waitForNonExistence(timeout: Self.timeout), "The sheet did not close")
        expectLineUp(says: "Lined up by RPM")
    }
}
