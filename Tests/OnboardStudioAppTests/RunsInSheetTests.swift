import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// **Start/Finish and Sectors…** on a session in runs (#1021), which is not seen.
@MainActor
@Suite("The start/finish sheet in runs (#1021)", .serialized)
struct RunsInSheetTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    private static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/.runs")
    private static let ungated = fixtures.appending(path: "autocross-no-gates.vbo")
    /// The same drive with a start and a finish gate in the file.
    private static let gated = fixtures.appending(path: "autocross.vbo")

    /// A session as the sheet has it, and as Done leaves it.
    @MainActor private final class Session {
        var entry: LogbookEntry
        /// How often Done had something to write.
        var writes = 0
        let tracks = TrackLibrary(
            directory: FileManager.default.temporaryDirectory.appending(path: "runs-in-sheet-\(UUID().uuidString)"))

        init(of file: URL) throws {
            let hash = try LogbookEntry.hash(of: file)
            entry = LogbookEntry(
                file: .init(path: file.path, contentHash: hash.hex, byteCount: hash.byteCount, importerID: "vbo"),
                trackName: "Lot 4", date: Date(timeIntervalSince1970: 1_800_000_000))
        }

        func time(between lines: RunLines) -> MappingReadingQueue.Outcome {
            LogbookReferences.timeInRuns(&entry, between: lines, through: mappings, tracks: tracks, among: [])
        }

        func time(by timing: SessionTiming) -> MappingReadingQueue.Outcome {
            LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks)
        }

        func basis() throws -> SessionTimingBasis {
            try #require(LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks))
        }

        func sheet(choosing: SessionTiming.Source? = nil) -> StartFinishSheet {
            let (entry, tracks) = (entry, tracks)
            return StartFinishSheet(
                request: StartFinishRequest(entry: entry, choosing: choosing),
                load: { LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks) },
                save: { [self] timing, _, _ in
                    writes += 1
                    if let timing { _ = time(by: timing) }
                    return nil
                },
                saveRuns: { [self] lines, _ in
                    writes += 1
                    _ = time(between: lines)
                    return nil
                }, reach: { _, _ in CircuitReach(edit: .init(), words: "", key: "") })
        }
    }

    /// `session`'s sheet once it has read it, in a window nobody sees, showing it in `form`: Laps or Runs is not there
    /// until it has, and a sheet that never gets so far fails here.
    private static func shown(
        _ session: Session, in form: String, choosing: SessionTiming.Source? = nil
    ) async throws -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: -5_000, y: -5_000, width: 860, height: 600), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: session.sheet(choosing: choosing))
        window.orderBack(nil)
        func picker(in view: NSView?) -> NSSegmentedControl? {
            guard let view else { return nil }
            if let control = view as? NSSegmentedControl, control.label(forSegment: 0) == "Laps" { return control }
            return view.subviews.lazy.compactMap(picker).first
        }
        try await until("The sheet did not read the session") { picker(in: window.contentView) != nil }
        let control = try #require(picker(in: window.contentView))
        #expect(control.label(forSegment: control.selectedSegment) == form)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    /// Waits for `isSo`, for as long as a loaded machine may need and no longer than it takes.
    private static func until(_ failure: Comment, _ isSo: () -> Bool) async throws {
        for _ in 0..<600 where !isSo() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(isSo(), failure)
    }

    private static func size(_ session: Session, in form: String) async throws -> CGSize {
        let window = try await shown(session, in: form)
        defer { window.orderOut(nil) }
        return try #require(window.contentView).fittingSize
    }

    /// As high in runs as in laps, and no higher than a Logbook of 1000 × 620, its first size, has room for under its
    /// toolbar of 52.
    @Test func itIsNoHigherInRuns() async throws {
        let session = try Session(of: Self.ungated)
        let laps = try await Self.size(session, in: "Laps")
        let lines = try #require(RunLines.suggested(in: session.basis().file)).lines
        #expect(session.time(between: lines) == .read)
        let runs = try await Self.size(session, in: "Runs")
        #expect(runs.width == 860 && laps.width == 860)
        #expect(runs.height <= laps.height && laps.height <= 620 - 52, "\(runs.height), \(laps.height)")
    }

    /// Return in `window`, which is Done; `false` while Done cannot be pressed.
    private static func pressReturn(in window: NSWindow) throws -> Bool {
        let press = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        return window.performKeyEquivalent(with: press)
    }

    /// Opens the sheet in `form` and presses Done as soon as it can be, with a moment for what that would write.
    private static func pressDone(
        in session: Session, in form: String, choosing: SessionTiming.Source? = nil
    ) async throws {
        let window = try await shown(session, in: form, choosing: choosing)
        defer { window.orderOut(nil) }
        let isPressed = try pressReturn(in: window)
        try #require(isPressed, "Done was not pressed")
        for _ in 0..<20 where session.writes == 0 { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// Opening the sheet and pressing Done changes no session that something times, whatever gates its file has: one in
    /// laps, one in runs, and one opened from the circuit's card.
    @Test func doneWithNothingChangedLeavesTheSession() async throws {
        let session = try Session(of: Self.gated)
        let lines = try #require(session.basis().fileRunLines)
        #expect(session.time(by: .own(lines.start)) == .read)
        try #require(!session.entry.isRuns && session.entry.completeLapCount > 0)
        let inLaps = session.entry
        try await Self.pressDone(in: session, in: "Laps")
        #expect(session.writes == 0 && session.entry == inLaps)
        try await Self.pressDone(in: session, in: "Laps", choosing: .circuit)
        #expect(session.writes == 0 && session.entry == inLaps)

        #expect(session.time(between: lines) == .read)
        let inRuns = session.entry
        try #require(inRuns.isRuns)
        try await Self.pressDone(in: session, in: "Runs")
        #expect(session.writes == 0 && session.entry == inRuns)
        try await Self.pressDone(in: session, in: "Runs", choosing: .circuit)
        #expect(session.writes == 0 && session.entry == inRuns)
    }

    /// And Return is Done: one that nothing has timed opens in runs between its file's gates, and is kept so.
    @Test func oneNothingHasTimedTakesItsFilesGates() async throws {
        let session = try Session(of: Self.gated)
        try #require(session.entry.isUntimed)
        let gates = try #require(session.basis().fileRunLines)
        let window = try await Self.shown(session, in: "Runs")
        defer { window.orderOut(nil) }
        // Once its runs are counted.
        try await Self.until("Done wrote nothing") {
            _ = try? Self.pressReturn(in: window)
            return session.writes > 0
        }
        #expect(session.writes == 1 && session.entry.runLines == gates)
    }
}

private let mappings = LogbookMappings(allSessions: .init(), processing: .init(), cars: [])
