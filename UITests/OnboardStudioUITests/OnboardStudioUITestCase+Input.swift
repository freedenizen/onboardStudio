import CoreGraphics
import XCTest

/// The pointer on CI's runner reaches a point seconds after XCUITest has sent it there. The
/// recordings show it gliding across the screen at a few hundred points a second. XCUITest does
/// not wait for it to arrive, so anything that acts wherever the pointer is acted in the wrong
/// place:
/// - A scroll went to the preview it was crossing, not the inspector (#883).
/// - A submenu closed under a pointer that was still crossing its parent's rows (#884).
///
/// These helpers wait for the pointer to arrive, and for the keyboard focus a click gives, which
/// are the states those actions need.
extension OnboardStudioUITestCase {
    /// Where the pointer is now. This uses the screen coordinates an element's frame is in: points,
    /// origin at the top left of the main display.
    var pointerLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// Moves the pointer to `coordinate` and waits until it is inside `area`. Does nothing when it
    /// is already there.
    func movePointer(
        to coordinate: XCUICoordinate, into area: CGRect, _ what: String, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard !area.contains(pointerLocation) else { return }
        coordinate.hover()
        let arrived = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in area.contains(self.pointerLocation) }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [arrived], timeout: Self.timeout), .completed,
            "The pointer did not reach \(what) at \(area): it is at \(pointerLocation)", file: file, line: line)
    }

    /// Puts the pointer on `element`'s middle, where a scroll or a hover acts on it.
    func movePointer(onto element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        movePointer(
            to: element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), into: element.frame, what,
            file: file, line: line)
    }

    /// Whether keyboard focus is in `element`: the field editor that takes the typing is the
    /// field's child, so the field itself may not report focus while it is being edited.
    @MainActor
    func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        if (element.value(forKey: "hasKeyboardFocus") as? Bool) == true { return true }
        return element.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch.exists
    }

    /// Waits for keyboard focus to be in `element`. A click is sent before the app has acted on
    /// it, so a key typed straight after it can reach whatever had the focus before (#885).
    @MainActor
    func expectKeyboardFocus(
        in element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.hasKeyboardFocus(element) }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [focused], timeout: Self.timeout), .completed, "\(what) has no keyboard focus",
            file: file, line: line)
    }
}
