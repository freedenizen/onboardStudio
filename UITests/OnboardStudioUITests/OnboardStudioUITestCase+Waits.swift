import XCTest

/// Waits that look before they wait (#1034).
///
/// `waitForExistence(timeout:)` and `XCTWaiter` pause for a second before their first look. Nearly
/// everything a test waits for is there by then, and at about 750 waits a shard the pauses came to
/// 12 minutes of it. These look at once, and only wait when the thing is not there yet.
///
/// The pause also hid what a test did not wait for, so not every wait is one of these. Keep
/// `waitForExistence`, or `expect(…, settled: true)`, where the next line reads something once
/// (`.exists`, `.value`, a count), where it clicks or types into something other than what was
/// waited for, and where the test says that nothing changed: a wrong change needs time to show.
extension XCUIElement {
    /// Whether the element is there, or comes within `timeout`. For a wait that another wait follows.
    func isThere(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    /// The same, for an element about to be clicked. One that has only just come can be in the tree
    /// before it can be clicked: a menu's items are there while the menu is closed, and a sheet's
    /// buttons while it opens. So this gives it up to two seconds more to be enabled and in reach.
    /// After that it says yes all the same, as `waitForExistence` did: an element below the fold is
    /// not in reach until it is revealed.
    func isReady(within timeout: TimeInterval) -> Bool {
        guard isThere(within: timeout) else { return false }
        let deadline = Date(timeIntervalSinceNow: 2)
        while !(isHittable && isEnabled), Date() < deadline { usleep(50_000) }
        return true
    }

    /// Whether the element is there and its value or its label passes `test`, by one look.
    func reads(_ test: (String) -> Bool) -> Bool {
        // A snapshot throws when the element is not there, where `value` would fail the test.
        guard exists, let now = try? snapshot() else { return false }
        return (now.value as? String).map(test) == true || test(now.label)
    }
}

extension OnboardStudioUITestCase {
    /// Waits until the status line contains `text`. Like the two below, it is done at the first look
    /// when that is so already; `settled` has it wait a second before it looks, for a test that goes
    /// on to read something once (`OnboardStudioUITestCase+Waits.swift`, #1034).
    func expectStatus(
        containing text: String, settled: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) {
        if !settled, statusLine.reads({ $0.range(of: text, options: .caseInsensitive) != nil }) { return }
        let predicate = NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: statusLine)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(
            result, .completed, "Status line never said “\(text)”; last: \(statusLine.value ?? "nil")",
            file: file, line: line)
    }

    /// Waits until the element's value or label equals `text`.
    func expect(
        _ element: XCUIElement, toRead text: String, settled: Bool = false, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // Many a field has no label, so a look for no words at all is answered before they have gone.
        if !settled, !text.isEmpty, element.reads({ $0 == text }) { return }
        let predicate = NSPredicate(format: "value == %@ OR label == %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(result, .completed, "Expected “\(text)”, got \(element.value ?? "nil")", file: file, line: line)
    }

    /// Waits until the element's value or label contains `text`, for readouts that carry a number
    /// alongside their wording.
    func expect(
        _ element: XCUIElement, toContain text: String, settled: Bool = false, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if !settled, element.reads({ $0.contains(text) }) { return }
        let predicate = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: Self.timeout)
        XCTAssertEqual(
            result, .completed, "Expected something containing “\(text)”, got \(element.value ?? "nil")",
            file: file, line: line)
    }

    /// The menu item called `title` that is on screen: a context menu's items share their titles
    /// with the menu bar's, which are always in the accessibility tree.
    @MainActor
    func visibleMenuItem(_ title: String) -> XCUIElement? {
        let items = app.menuItems.matching(NSPredicate(format: "title == %@", title))
        let deadline = Date().addingTimeInterval(Self.timeout)
        while Date() < deadline {
            if let item = items.allElementsBoundByIndex.first(where: \.isHittable) { return item }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return nil
    }

    @MainActor
    func words(of text: XCUIElement) -> String {
        if let value = text.value as? String, !value.isEmpty { return value }
        return text.label
    }
}
