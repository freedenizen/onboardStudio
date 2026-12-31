import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Laps that a line of the video's own times go to the Logbook with the line, so that whatever is read of the session
/// later is read of the laps it lists (#985). A file with none of its own that is added to a video has its circuit's
/// (#989).
@Suite("Laps timed by a video's own line keep it in the Logbook (#985, #989)", .serialized)
struct VideosOwnLineTests {
    let files = FileTimingTests()
    var logbook: Logbook { files.logbook }

    private func expectItsLapsReadBack(_ entry: LogbookEntry, timedBy line: LapLineSpec) throws {
        #expect(try entry.laps.map(\.seconds) == FileTimingTests.seconds(of: FileTimingTests.counted, by: line))
        #expect(entry.lapTiming?.line == line)
        let read = try files.read(entry)
        #expect(entry.timesLapsAlike(read) && LapsUnavailable(entry, readAs: read) == nil)
    }

    /// Time in Runs and then Time in Laps in a video with laps of its own, whose file has been counted by its logger.
    /// The line may be the circuit's.
    @Test(arguments: [false, true]) func backInLapsTheSessionHasTheLine(isTheCircuits: Bool) async throws {
        defer { files.forget() }
        let line = try FileTimingTests.line(at: 60)
        if isTheCircuits { try files.save(line: line) }
        let entry = try await files.add(FileTimingTests.counted)
        #expect(try entry.laps.map(\.seconds) != FileTimingTests.seconds(of: FileTimingTests.counted, by: line))
        var settings = DataInputSettings(lapLine: line)
        (settings.importerID, settings.logbookEntryID) = (entry.file.importerID, entry.id)
        let input = Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        var editor = OldVideoRunsTests.Editor(project: Project(inputs: [input]), logbook: logbook, tracks: files.tracks)
        #expect(try !editor.compile())
        editor.place(RunLines(start: line, finish: try FileTimingTests.line(at: 90)))
        #expect(try editor.compile())
        #expect(logbook.entry(id: entry.id)?.isRuns == true)
        editor.place(nil)
        #expect(try editor.compile())

        let now = try #require(logbook.entry(id: entry.id))
        try expectItsLapsReadBack(now, timedBy: line)
        #expect(now.lapTiming?.source == (isTheCircuits ? .circuit : .own))
    }

    /// A line set in the video before the file, just added, has been entered.
    @Test func aLineSetWhileTheFileIsAddedIsNoted() throws {
        defer { files.forget() }
        let line = try FileTimingTests.line(at: 60)
        let settings = DataInputSettings(lapLine: line)
        let session = try ProjectCompiler.importData(at: FileTimingTests.counted, settings: settings)
        var request = ProjectLogbook.Request(url: FileTimingTests.counted, session: session)
        request.timed = TimedFile(
            of: session, at: FileTimingTests.counted, settings: settings, mappings: AttributeMappingResolver(),
            tracks: files.tracks)
        let entry = try ProjectLogbook.enter(request, into: logbook).entry
        try expectItsLapsReadBack(entry, timedBy: line)
        #expect(entry.lapTiming?.source == .own)
    }

    /// The line was never crossed: it is not what times the file, which is timed as without it.
    @Test func aLineNeverCrossedLeavesTheFileItsLaps() throws {
        defer { files.forget() }
        let settings = DataInputSettings(lapLine: try FileTimingTests.uncrossed())
        let session = try ProjectCompiler.importData(at: FileTimingTests.counted, settings: settings)
        var request = ProjectLogbook.Request(url: FileTimingTests.counted, session: session)
        request.timed = TimedFile(
            of: session, at: FileTimingTests.counted, settings: settings, mappings: AttributeMappingResolver(),
            tracks: files.tracks)
        let entry = try ProjectLogbook.enter(request, into: logbook).entry
        let own = try FormatDetector.importSession(at: FileTimingTests.counted)
        #expect(entry.laps.map(\.seconds) == own.laps.listed.map(\.duration) && entry.lapTiming?.source == .file)
    }

    // MARK: - #989

    /// The circuit's line may be one that ships with the app.
    @Test(arguments: [false, true]) func aFileWithNoLapsAddedToAVideoHasItsCircuits(ships: Bool) throws {
        defer { files.forget() }
        let line = try FileTimingTests.line(at: 20)
        try files.save(line: line)
        let url = try files.lapless()
        let tracks =
            ships
            ? TrackLibrary(directory: files.directory.appending(path: "Nobodys"), builtIn: files.tracks.directory)
            : files.tracks
        let settings = DataInputSettings()
        let session = try ProjectCompiler.importData(at: url, settings: settings)
        try #require(session.laps.isEmpty)
        var request = ProjectLogbook.Request(
            url: url, session: session, circuitID: CircuitCatalog.identify(session)?.circuit.id)
        request.timed = TimedFile(
            of: session, at: url, settings: settings, mappings: AttributeMappingResolver(), tracks: tracks)
        let entry = try ProjectLogbook.enter(request, into: logbook).entry
        #expect(entry.completeLapCount > 1 && entry.bestLap != nil && !entry.corners.isEmpty)
        #expect(try entry.laps.map(\.seconds) == FileTimingTests.seconds(of: url, by: line))
        #expect(entry.lapTiming == .circuit(line, sectors: SectorSpec()))
    }
}
