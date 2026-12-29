import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// The sheet that lines a session's second logger up by hand (#936), which is not seen.
@MainActor
@Suite("The sheet that lines a logger up by hand (#936)", .serialized)
struct LoggerByHandSheetTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    private static let long = "a-logger-with-the-kind-of-name-that-a-car-its-driver-the-date-and-the-circuit-make.csv"

    private static func session(_ role: ChannelRole, seconds: Int, from start: Double) -> TelemetrySession {
        let times = (0..<seconds * 10).map { Double($0) / 10 }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(
                    role: role, name: "one", unit: .none, times: times,
                    values: times.map { sin(($0 + start) / 7) + 0.4 * sin(($0 + start) / 2.3) })
            ])
    }

    private static func state(_ logger: ChannelRole = .rpm, _ change: (inout LoggerByHand) -> Void) -> LoggerByHand {
        let matching = LoggerMatching(
            session: session(.rpm, seconds: 1_500, from: 0), logger: session(logger, seconds: 900, from: 95.5))
        var state = LoggerByHand(matching, loggerName: long, before: nil)
        change(&state)
        return state
    }

    /// Every state the sheet has, by name.
    private static var phases: [(name: String, phase: LoggerByHandSheet.Phase)] {
        [
            ("reading", .reading), ("unreadable", .unreadable(.loggerNotFound)),
            ("start", .ready(state { _ in })), ("matched", .ready(state { $0.offset = 95.5 })),
            (
                "close",
                .ready(
                    state {
                        $0.offset = 95.6
                        $0.shown = 60
                        $0.look(at: 400)
                    })
            ),
            ("outside", .ready(state { $0.offset = 99_999.123 })), ("edge", .ready(state { $0.offset = 1_490 })),
            ("nothing shared", .ready(state(.oilPressure) { $0.offset = 95.5 })),
        ]
    }

    private static func sheet(_ phase: LoggerByHandSheet.Phase) -> LoggerByHandSheet {
        let file = LogbookEntry.SourceFile(path: "/nowhere/\(long)", contentHash: "b", byteCount: 1, importerID: "x")
        let entry = LogbookEntry(
            file: .init(path: "/nowhere/gps.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        return LoggerByHandSheet(
            request: LoggerByHandRequest(entry: entry, file: file), load: { .notRead(.loggerNotFound) },
            save: { _ in true }, phase: phase)
    }

    /// One size, whatever it says, which goes under the toolbar of a Logbook on a screen of 1,024 × 768 points; and all
    /// it says goes into that.
    @Test func itIsOneSizeWhichFitsASmallScreen() throws {
        // CI's screen leaves a window 674 points, of which its title bar and toolbar take at most 90.
        #expect(LoggerByHandSheet.size.height <= 674 - 90 && LoggerByHandSheet.size.width <= 1_024)
        for (name, phase) in Self.phases {
            let sheet = Self.sheet(phase)
            #expect(NSHostingView(rootView: sheet).fittingSize == LoggerByHandSheet.size, "\(name)")
            let needs = NSHostingView(
                rootView: sheet.content.frame(width: LoggerByHandSheet.size.width)
            ).fittingSize
            #expect(needs.height <= LoggerByHandSheet.size.height, "\(name) needs \(needs.height)")
        }
    }

    @Test func theTimeIsWrittenAtRoundMoments() {
        #expect(LoggerByHandControls.marks(in: 0...1_500) == [0, 300, 600, 900, 1_200, 1_500])
        #expect(LoggerByHandControls.marks(in: 371.3...381.3) == [372, 374, 376, 378, 380])
        #expect(LoggerByHandControls.marks(in: 0...0) == [0])
    }

    /// What the sheet holds, for the controls to change.
    @Observable final class Held {
        var state: LoggerByHand
        var offsets: [Double] = []
        init(_ state: LoggerByHand) { self.state = state }
    }

    private struct Controls: View {
        let held: Held

        var body: some View {
            LoggerByHandControls(
                state: Binding(
                    get: { held.state },
                    set: {
                        held.state = $0
                        held.offsets.append($0.offset)
                    }), loggerName: "ecu.csv")
        }
    }

    private static func fields(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + view.subviews.flatMap(fields)
    }

    /// The traces follow every digit: Tab does not leave the only field of a sheet unless the Mac's Keyboard navigation
    /// is on, and Line Up is no way to see where a file would lie.
    @Test func whatIsTypedIsDrawnAsItIsTyped() async throws {
        final class KeyWindow: NSWindow {
            override var isKeyWindow: Bool { true }
        }
        let held = Held(Self.state { $0.offset = 5 })
        let window = KeyWindow(
            contentRect: CGRect(origin: CGPoint(x: -9_000, y: -9_000), size: LoggerByHandSheet.size),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: Controls(held: held))
        window.contentView = host
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        let field = try #require(Self.fields(in: host).first)
        try #require(window.makeFirstResponder(field))
        try await Task.sleep(for: .milliseconds(200))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        for typed in ["9", "5", ".", "5"] {
            editor.insertText(typed, replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(held.offsets == [9, 95, 95.5] && field.stringValue == "95.5", "\(held.offsets) \(field.stringValue)")
        // Less than nothing: the sign alone is no number yet, and what is typed after it is not lost.
        editor.selectAll(nil)
        for typed in ["-", "0", ".", "0", "5"] {
            editor.insertText(typed, replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(held.state.offset == -0.05 && field.stringValue == "-0.05", "\(held.offsets) \(field.stringValue)")
        // Nudged with the keyboard still in the field, it shows the new offset, and the old one is not back when it is
        // left; nor is the offset gone with the text.
        held.state.nudge(by: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(field.stringValue == "0.95")
        editor.selectAll(nil)
        editor.insertText("", replacementRange: editor.selectedRange())
        try await Task.sleep(for: .milliseconds(100))
        window.makeFirstResponder(nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(held.state.offset == 0.95 && field.stringValue == "0.95", "\(held.offsets) \(field.stringValue)")
    }
}
