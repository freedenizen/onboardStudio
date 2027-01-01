import Foundation
import Importers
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
        (entry.laps[1].cones, entry.laps[2].offCourse) = (2, true)
        entry.applyPenalties()
        let inRuns = entry
        let own = SessionTiming.own(lines.start)
        // A line the car never crosses leaves it in runs.
        var away = lines.start
        away.latitude += 0.02
        #expect(LogbookReferences.retime(&entry, by: .own(away), through: mappings, tracks: tracks) == .unreadable)
        #expect(entry == inRuns)
        #expect(LogbookReferences.retime(&entry, by: own, through: mappings, tracks: tracks) == .read)
        #expect(!entry.isRuns && entry.course == nil && entry.coursePath.isEmpty && entry.lapTiming == own)
        #expect(entry.completeLapCount > 0 && entry.laps.allSatisfy { $0.cones == 0 && !$0.offCourse })
        #expect(SessionTimes(of: inRuns).words(changingTo: SessionTimes(of: entry)).contains(" → 2 laps, best "))
    }

    /// The runs of the fixture from a logger that was stopped in the first of them, before the course passes the start
    /// again, and started at once: a file in two recordings.
    private func inTwoRecordings() throws -> URL {
        let session = try FormatDetector.importSession(at: Self.ungated)
        let (latitude, longitude, speed) = try (
            #require(session[.latitude]), #require(session[.longitude]), #require(session[.speed])
        )
        var text = "This file is created using RaceChrono Pro v9.1.3 ( http://racechrono.com/ ).\nFormat,3\n"
        text += "Session title,\"Lot 4\"\nSession type,Lap timing\nTrack name,\"Lot 4\"\nDriver name,\"\"\n"
        text += "Created,13/11/2026,10:00\nNote,\"\"\n\n"
        text += "timestamp,fragment_id,latitude,longitude,speed\nunix time,,deg,deg,m/s\n,,100: gps,100: gps,100: gps\n"
        let started = try #require(speed.times.first { (speed.value(at: $0) ?? 0) > 5 })
        for (index, time) in latitude.times.enumerated() {
            let fields = [
                String(format: "%.2f", 1_794_564_000 + time), time < started + 8 ? "0" : "1",
                String(format: "%.8f", latitude.values[index]), String(format: "%.8f", longitude.values[index]),
                String(format: "%.3f", speed.value(at: time) ?? 0),
            ]
            text += fields.joined(separator: ",") + "\n"
        }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let url = files.directory.appending(path: "two-recordings.csv")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Without the stop, the run it cut in two is one and every run after it has another number: the cones would go to
    /// the wrong one. And what is said of the lines is what they give.
    @Test func aStopOfTheLoggerMovesNoCones() async throws {
        defer { files.forget() }
        var entry = try await files.add(inTwoRecordings())
        // The gates of the same drive, which the car crosses well before it stops.
        var lines = try #require(RunLines(FormatDetector.importSession(at: RunImportTests.vbo).lapGeometry))
        #expect(time(&entry, between: lines) == .read)
        // The stop ends run 1; what is left of it goes from line to line too, and is too short to be a run with a time.
        try #require(entry.laps.map(\.isComplete) == [false, false, true, false], "\(entry.laps)")
        (entry.laps[2].cones, entry.laps[3].offCourse) = (2, true)
        entry.applyPenalties()
        let file = try basis(entry).file
        #expect(file.recordings.count == 2)
        // A metre on, every run is the one it was.
        lines.finish.longitude -= 1 / 76_000
        let preview = try #require(TimingPreview.make(of: file, between: lines, for: entry) { false })
        #expect(time(&entry, between: lines) == .read)
        #expect(entry.laps.map(\.cones) == [0, 0, 2, 0])
        #expect(entry.laps.map(\.offCourse) == [false, false, false, true])
        #expect(SessionTimes(of: entry) == preview.times)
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
