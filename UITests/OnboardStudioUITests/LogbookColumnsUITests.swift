import XCTest

// ci-shard: 4
/// J38: the Logbook is three columns, as Mail is (#503) — the sidebar, the sessions and the session
/// chosen. The toolbar follows the columns, so no button sits across the session's edge however
/// wide it is dragged, and the personal-best star leads the table, so a narrow table keeps it, with
/// the best lap in view beside the date (#790). With the toolbar's labels shown, the list's buttons
/// still fit over the list in the narrowest window (#809).
final class LogbookColumnsUITests: OnboardStudioUITestCase {
    private var window: XCUIElement { app.windows["Logbook"] }
    private var table: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "logbook.table").firstMatch
    }
    private var detail: XCUIElement { app.staticTexts["logbook.detail.laps"] }

    /// The session's left edge: the split view's divider furthest to the right.
    private var edge: XCUIElement {
        window.splitters.allElementsBoundByIndex.max { $0.frame.midX < $1.frame.midX } ?? window.splitters.firstMatch
    }

    @MainActor
    func testTheToolbarFollowsTheColumnsAndTheStarLeads() throws {
        launch(logbook: true)
        XCTAssertTrue(window.waitForExistence(timeout: Self.timeout), "No Logbook at launch")
        // The display mode is kept in the real preferences (`NSToolbar Configuration logbook`): the
        // test starts from the default and leaves it there, whatever the one before did.
        toolbar("Icon Only")
        addTeardownBlock { [self] in MainActor.assumeIsolated { toolbar("Icon Only") } }
        testing("Add Fixture Track Day")
        let done = app.buttons["trackday.done"]
        XCTAssertTrue(done.waitForExistence(timeout: Self.timeout), "No Add Track Day sheet")
        XCTAssertTrue(app.staticTexts["trackday.summary"].waitForExistence(timeout: Self.timeout * 3))
        done.click()
        let rows = table.descendants(matching: .any).matching(
            NSPredicate(
                format: "elementType == %d OR elementType == %d", XCUIElement.ElementType.tableRow.rawValue,
                XCUIElement.ElementType.outlineRow.rawValue))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: Self.timeout), "No sessions listed")
        // Near the row's leading edge: on CI's 1,024-point screen the table scrolls sideways, and the
        // middle of a row lies outside the column it is in.
        rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).click()
        XCTAssertTrue(detail.waitForExistence(timeout: Self.timeout), "No detail for the selected session")

        try expectTheToolbarToFollow("at the session's narrowest")
        try expectTheStarFirstAndInView("at the session's narrowest")

        let grab = edge.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.click(forDuration: 0.3, thenDragTo: grab.withOffset(CGVector(dx: -300, dy: 0)))
        try expectTheToolbarToFollow("at the session's widest")
        try expectTheStarFirstAndInView("at the session's widest")

        // In the narrowest window the list's column is at its minimum, and its toolbar still fits
        // it: with the window's title in the toolbar, Add Files and Export spilled over the edge.
        // Labels widen the window, past the screen's edge on CI, and hiding them does not narrow it:
        // Icon Only puts back the frame from before the labels, and then the width from before this.
        let wide = window.frame.width
        addTeardownBlock { [self] in
            MainActor.assumeIsolated {
                toolbar("Icon Only")
                repeatWhile(!cornerIsOnScreen)
                widen(by: wide - window.frame.width)
            }
        }
        widen(by: -900)
        try expectTheToolbarToFollow("in the narrowest window")
        try expectTheStarFirstAndInView("in the narrowest window")

        // Each item is as wide as its label once labels are shown; the list's column widens to
        // hold them, with the window open (#809). macOS 26.7's toolbar menu offers no Text Only,
        // but a preference from an earlier macOS can ask for it.
        for mode in ["Icon and Text", "Text Only"] {
            toolbar(mode)
            repeatWhile(listColumnWidth < Self.labelledListMinimum - 1)
            // AppKit widens the window just to its new minimum. Past the screen's edge — CI's screen
            // is 1,024 points, and the window then about 1,160 — its corner cannot be dragged, but
            // the frames still read true.
            XCTContext.runActivity(
                named: "With \(mode): the window is \(window.frame.width) wide, to \(window.frame.maxX) "
                    + "on a \(screenWidth)-point screen; the list's column is \(listColumnWidth)"
            ) { _ in }
            if cornerIsOnScreen { widen(by: -900) }
            try expectTheToolbarToFollow("with \(mode), in the narrowest window")
        }
    }

    /// The list's column at its narrowest with the toolbar's labels shown, on every macOS (#809).
    private static let labelledListMinimum: CGFloat = 630

    /// The list's column: from the sidebar's divider to the session's.
    @MainActor
    private var listColumnWidth: CGFloat {
        let dividers = window.splitters.allElementsBoundByIndex.map { $0.frame.midX }
        return (dividers.max() ?? 0) - (dividers.min() ?? 0)
    }

    /// The screen's width in points: the menu bar's.
    @MainActor
    private var screenWidth: CGFloat { app.menuBars.firstMatch.frame.width }

    /// Whether the window's bottom-right corner, which `widen(by:)` drags, is on the screen.
    @MainActor
    private var cornerIsOnScreen: Bool { window.frame.maxX <= screenWidth }

    /// Waits up to five seconds while `condition` holds: for the window's layout to follow a change
    /// made through the Testing menu, which takes a turn of the app's run loop.
    @MainActor
    private func repeatWhile(_ condition: @autoclosure () -> Bool) {
        let deadline = Date.now.addingTimeInterval(5)
        while condition(), Date.now < deadline { RunLoop.current.run(until: .now.addingTimeInterval(0.2)) }
    }

    /// Shows the Logbook's toolbar as `mode`, as its shortcut menu does, while the window is open.
    @MainActor
    private func toolbar(_ mode: String) {
        testing("More Fixtures", "Show Logbook Toolbar as \(mode)")
    }

    /// Drags the window's bottom-right corner sideways; it stops at the window's minimum. The frame
    /// is kept in the real preferences (`NSWindow Frame logbook`), so a narrowed window is widened
    /// again when the test ends, or the next test — and the Mac's own Logbook — would open narrow.
    @MainActor
    private func widen(by points: CGFloat) {
        guard abs(points) > 1, window.exists else { return }
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(
            CGVector(dx: -2, dy: -2))
        corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: points, dy: 0)))
    }

    /// No control in the toolbar, nor the label under one, runs across the session's edge; New
    /// Project is over the session and the list's buttons over the list.
    @MainActor
    private func expectTheToolbarToFollow(_ when: String) throws {
        let line = edge.frame.midX
        let items = window.toolbars.firstMatch.descendants(matching: .any).allElementsBoundByIndex.filter {
            [.button, .menuButton, .popUpButton, .radioButton, .searchField, .staticText].contains($0.elementType)
                && $0.frame.width > 0
        }
        let controls = items.filter { $0.elementType != .staticText }
        XCTAssertFalse(controls.isEmpty, "\(when): no toolbar controls found")
        for control in items {
            let name =
                [control.identifier, control.label, control.title, control.value as? String ?? ""]
                .first { !$0.isEmpty } ?? "\(control.elementType)"
            XCTAssertFalse(
                control.frame.minX < line && control.frame.maxX > line,
                "\(when): \(name) runs across the session's edge at \(line): \(control.frame)")
        }
        let newProject = app.menuButtons["logbook.newProject"]
        XCTAssertTrue(newProject.exists, "No New Project in the toolbar")
        XCTAssertGreaterThan(newProject.frame.minX, line, "\(when): New Project is not over the session")
        // On macOS 26.7 a column's toolbar items do not go into the overflow menu when the column is
        // too narrow for them; they run on over its edge, so the column is kept as wide as its
        // toolbar (#803). Whatever of the list's buttons is shown is over the list.
        let list = ["logbook.newTrackDay", "logbook.addTrackDay", "logbook.transfer", "logbook.view"].compactMap {
            identifier in controls.first { $0.identifier == identifier }
        }
        XCTAssertFalse(list.isEmpty, "\(when): none of the list's controls is in the toolbar")
        for control in list {
            XCTAssertLessThan(control.frame.maxX, line, "\(when): \(control.identifier) is not over the list")
        }
    }

    /// PB is the table's first column, and all of it is in view; so is the best lap's column, which
    /// a table at the window's first size scrolled out of sight (#790).
    @MainActor
    private func expectTheStarFirstAndInView(_ when: String) throws {
        let headers = table.descendants(matching: .button).allElementsBoundByIndex
            .filter { $0.frame.width > 0 }
            .sorted { $0.frame.minX < $1.frame.minX }
        let first = try XCTUnwrap(headers.first, "\(when): the table has no column headers")
        XCTAssertEqual(first.title.isEmpty ? first.label : first.title, "PB", "\(when): PB is not the first column")
        XCTAssertTrue(
            table.frame.contains(first.frame), "\(when): PB is not all in view: \(first.frame) in \(table.frame)")
        let best = try XCTUnwrap(
            headers.first { ($0.title.isEmpty ? $0.label : $0.title) == "Best" }, "\(when): no Best column")
        XCTAssertTrue(
            table.frame.contains(best.frame), "\(when): Best is not all in view: \(best.frame) in \(table.frame)")
    }
}
