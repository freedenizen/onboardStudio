import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A session of the Logbook timed in runs, moved to other lines and put back in laps, with no video (#1021).
@Suite("A session timed in runs in the Logbook (#1021)", .serialized)
struct RunTimingTests {
    static let ungated = TrackDayImportTests.fixtures.appending(path: ".runs/autocross-no-gates.vbo")

    let files = FileTimingTests()
    let mappings = LogbookMappings()
    var tracks: TrackLibrary { files.tracks }

    func suggested(for entry: LogbookEntry) throws -> RunLines {
        try #require(RunLines.suggested(in: basis(entry).file)).lines
    }

    func basis(_ entry: LogbookEntry) throws -> SessionTimingBasis {
        try #require(LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks))
    }

    func time(
        _ entry: inout LogbookEntry, between lines: RunLines, among others: [LogbookEntry] = []
    ) -> MappingReadingQueue.Outcome {
        LogbookReferences.timeInRuns(&entry, between: lines, through: mappings, tracks: tracks, among: others)
    }

    /// A file without gates comes in with nothing to time it. The driving suggests both lines; what they give is said
    /// before they are kept, and is what reading the file with them gives.
    @Test func whatIsSaidOfTheLinesIsWhatTheyGive() async throws {
        defer { files.forget() }
        let added = try await files.add(Self.ungated)
        #expect(!added.isRuns && added.completeLapCount == 0)
        let basis = try basis(added)
        #expect(basis.runLines == nil && basis.fileRunLines == nil && basis.timing == nil)
        let lines = try suggested(for: added)
        let preview = try #require(TimingPreview.make(of: basis.file, between: lines, for: added) { false })
        let runs = try #require(preview.runs)
        #expect(runs.count == 3 && runs.unfinished == [3] && runs.unfinishedWords == "Run 3 is a DNF.")

        var entry = added
        entry.notes = "Windy"
        #expect(time(&entry, between: lines) == .read)
        #expect(entry.isRuns && entry.runLines == lines && entry.lapTiming == nil && entry.notes == "Windy")
        #expect(SessionTimes(of: entry) == preview.times)
        #expect(entry.laps.map(\.isComplete) == [true, true, false] && entry.bestLapNumber == 1)
        #expect(entry.course != nil && !entry.coursePath.isEmpty)
        let best = try #require(preview.bestLap)
        #expect(abs(best.upperBound - best.lowerBound - (try #require(entry.bestLap))) < 0.001)
        // Opened again, it is on the lines it has, which time nothing in laps.
        let again = try self.basis(entry)
        #expect(again.runLines == lines && again.timing == nil && !again.file.laps.areRuns)
        #expect(again.session.laps.areRuns)
    }

    @Test func theFilesOwnGatesAreThere() async throws {
        defer { files.forget() }
        let entry = try await files.add(RunImportTests.vbo)
        let basis = try basis(entry)
        #expect(entry.isRuns && basis.fileRunLines == entry.runLines && basis.runLines == entry.runLines)
    }

    /// Lines no run goes between are not written, and the session is as it was; nor for a file that is gone.
    @Test func whatGivesNoFinishedRunChangesNothing() async throws {
        defer { files.forget() }
        var entry = try await files.add(Self.ungated)
        var lines = try suggested(for: entry)
        #expect(time(&entry, between: lines) == .read)
        let before = entry
        lines.finish.latitude += 0.02
        #expect(time(&entry, between: lines) == .unreadable && entry == before)
        entry.file.path = "/nowhere/gone.vbo"
        entry.file.bookmark = nil
        let gone = entry
        #expect(try time(&entry, between: suggested(for: before)) == .missing && entry == gone)
    }

    /// Back in laps it is on no course, and timed by what it says.
    @Test func putBackInLapsItHasNoCourse() async throws {
        defer { files.forget() }
        var entry = try await files.add(Self.ungated)
        let lines = try suggested(for: entry)
        #expect(time(&entry, between: lines) == .read)
        let inRuns = entry
        let own = SessionTiming.own(lines.start)
        // A line the car never crosses leaves it in runs.
        var away = lines.start
        away.latitude += 0.02
        #expect(LogbookReferences.retime(&entry, by: .own(away), through: mappings, tracks: tracks) == .unreadable)
        #expect(entry == inRuns)
        #expect(LogbookReferences.retime(&entry, by: own, through: mappings, tracks: tracks) == .read)
        #expect(!entry.isRuns && entry.course == nil && entry.coursePath.isEmpty && entry.lapTiming == own)
        #expect(entry.completeLapCount > 0)
        #expect(SessionTimes(of: inRuns).words(changingTo: SessionTimes(of: entry)).contains(" → 2 laps, best "))
    }

    /// Written on the session as every other reading is, in one step of Undo, and a video that follows it has the lines.
    @MainActor @Test func itIsOneStepOfTheLogbooksUndo() async throws {
        defer { files.forget() }
        let added = try await files.add(Self.ungated)
        let lines = try suggested(for: added)
        let (logbook, tracks) = (files.logbook, tracks)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        let written = await writer.write(added.id, keepingModified: false, withLaps: true) { entry, mappings, tracks in
            LogbookReferences.timeInRuns(&entry, between: lines, through: mappings, tracks: tracks, among: [])
        }
        let before = try #require(written.replaced)
        let now = try #require(logbook.entry(id: added.id))
        #expect(written.outcome == .read && now.runLines == lines && now.course != nil && now.laps.count == 3)
        let setup = try #require(SessionLapSetup(of: now, definition: nil))
        #expect(setup.lapLine == lines.start && setup.runFinishLine == lines.finish)

        let change = LogbookChange(
            from: .init(entries: [before], days: [], cars: []), to: .init(entries: [now], days: [], cars: []))
        try logbook.apply(change.reversed)
        #expect(try #require(logbook.entry(id: added.id)).laps == added.laps)
        #expect(logbook.entry(id: added.id)?.runLines == nil && logbook.entry(id: added.id)?.course == nil)
        try logbook.apply(change)
        #expect(logbook.entry(id: added.id)?.runLines == lines && logbook.entry(id: added.id)?.course == now.course)
    }
}
