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

    private static let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/.runs/autocross-no-gates.vbo")

    private static func entry() throws -> LogbookEntry {
        let hash = try LogbookEntry.hash(of: file)
        return LogbookEntry(
            file: .init(path: file.path, contentHash: hash.hex, byteCount: hash.byteCount, importerID: "vbo"),
            trackName: "Lot 4", date: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private static func sheet(_ entry: LogbookEntry) -> StartFinishSheet {
        let tracks = TrackLibrary(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        return StartFinishSheet(
            request: StartFinishRequest(entry: entry),
            load: { LogbookReferences.timingBasis(of: entry, through: LogbookMappings(), tracks: tracks) },
            save: { _, _, _ in nil }, saveRuns: { _, _ in nil },
            reach: { _, _ in CircuitReach(edit: .init(), words: "", key: "") })
    }

    /// The sheet of `entry` once it has read the session and worked out what its lines give, in a window nobody sees.
    private static func shown(_ entry: LogbookEntry) async throws -> NSView {
        let host = NSHostingView(rootView: sheet(entry))
        let window = NSWindow(
            contentRect: CGRect(x: -5_000, y: -5_000, width: 860, height: 600), styleMask: [.titled],
            backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        for _ in 0..<60 { try await Task.sleep(for: .milliseconds(50)) }
        host.layoutSubtreeIfNeeded()
        if let folder = ProcessInfo.processInfo.environment["SHEET_PICTURES"],
            let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)
        {
            host.cacheDisplay(in: host.bounds, to: picture)
            try picture.representation(using: .png, properties: [:])?
                .write(to: URL(filePath: folder).appending(path: entry.isRuns ? "runs.png" : "laps.png"))
        }
        window.orderOut(nil)
        return host
    }

    /// As high in runs as in laps, and no higher than a Logbook at its first size has room for.
    @Test func itIsNoHigherInRuns() async throws {
        var entry = try Self.entry()
        let laps = try await Self.shown(entry).fittingSize
        let file = try #require(
            LogbookReferences.load(entry, through: LogbookMappings(), tracks: TrackLibrary.app))
        let lines = try #require(RunLines.suggested(in: file)).lines
        entry.readRuns(lines, of: file.timed(between: lines), among: [])
        let runs = try await Self.shown(entry).fittingSize
        print("SHEET", laps, runs)
        #expect(runs.width == laps.width && runs.height <= 568 && laps.height <= 568)
    }
}
