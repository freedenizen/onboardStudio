import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A session of the Logbook timed another way (#934): by its file's laps, its circuit's line or a line of its
/// own, and by another configuration's line when it is filed under that (#983).
@Suite("A session timed another way (#934, #983)", .serialized)
struct RetimingTests {
    let files = FileTimingTests()
    var tracks: TrackLibrary { files.tracks }
    let mappings = LogbookMappings()
    static let gates = SectorSpec(mode: .cornerAware, count: 2)

    func retime(_ entry: inout LogbookEntry, by timing: SessionTiming) -> MappingReadingQueue.Outcome {
        LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks)
    }

    func basis(_ entry: LogbookEntry) throws -> SessionTimingBasis {
        try #require(LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks))
    }

    // MARK: - Timing it

    /// By a line of its own, and back: the laps and everything worked out from them each time, and nothing the
    /// driver wrote.
    @Test func itsLapsAndFiguresAreReadByWhatTimesItNow() async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        entry.notes = "Windy"
        let before = entry
        let own = try FileTimingTests.line(at: 60)
        #expect(retime(&entry, by: .own(own, sectors: Self.gates)) == .read)
        #expect(entry.lapTiming == .own(own, sectors: Self.gates))
        #expect(try entry.laps.map(\.seconds) == FileTimingTests.seconds(of: FileTimingTests.counted, by: own))
        #expect(entry.laps.map(\.seconds) != before.laps.map(\.seconds))
        #expect(entry.sectorCount == 2 && entry.notes == "Windy" && entry.bestLap != nil && !entry.corners.isEmpty)
        // Whoever reads it finds those laps.
        #expect(try entry.timesLapsAlike(files.read(entry)))
        let old = try #require(before.lapTiming)
        #expect(retime(&entry, by: old) == .read)
        #expect(entry.laps == before.laps && entry.bestLap == before.bestLap && entry.lapTiming == before.lapTiming)
    }

    /// A file with no count of laps has its start gate's.
    @Test func theFilesLapsAreItsGatesWhereItCountedNone() async throws {
        defer { files.forget() }
        let added = try await files.add(FileTimingTests.gated)
        try #require(added.lapTiming?.source == .file && added.completeLapCount > 1)
        var entry = added
        #expect(try retime(&entry, by: .own(FileTimingTests.line(at: 60))) == .read)
        #expect(try entry.laps != added.laps && basis(entry).hasFileLaps)
        #expect(retime(&entry, by: .file(sectors: added.lapTiming?.sectors)) == .read)
        #expect(entry.laps == added.laps)
    }

    /// What gives no laps is not written, and the session is as it was.
    @Test func aLineThatGivesNoLapsChangesNothing() async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        let before = entry
        #expect(try retime(&entry, by: .own(FileTimingTests.uncrossed())) == .unreadable && entry == before)
        // Crossed, and only once more than it leaves out.
        var once = try FileTimingTests.line(at: 60)
        let crossings = try FileTimingTests.seconds(of: FileTimingTests.counted, by: once).count - 1
        once.ignoreFirstCrossings = crossings - 1
        #expect(retime(&entry, by: .own(once)) == .unreadable && entry == before)
        entry.file.path = "/nowhere/gone.csv"
        entry.file.bookmark = nil
        #expect(try retime(&entry, by: .own(FileTimingTests.line(at: 60))) == .missing)
        #expect(LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks) == nil)
        // Nor one without laps by its file's, when that has none.
        let other = FileTimingTests()
        defer { other.forget() }
        var bare = try await other.add(other.lapless())
        #expect(retime(&bare, by: .file()) == .unreadable && bare.lapTiming == nil)
    }

    // MARK: - What the sheet is opened with

    @Test func theSheetHasTheFileTheCircuitsLineAndWhatTimesIt() async throws {
        defer { files.forget() }
        let line = try FileTimingTests.line(at: 20)
        try files.save(line: line, sectors: Self.gates)
        var entry = try await files.add(files.lapless())
        try #require(entry.lapTiming?.source == .circuit)
        var basis = try basis(entry)
        #expect(basis.timing == entry.lapTiming && basis.circuitLine == line && basis.circuitConfiguration == nil)
        #expect(!basis.hasFileLaps && basis.hasPosition && basis.sectors == Self.gates)
        #expect(entry.timesLapsAlike(basis.session))
        // An earlier build's: found out.
        entry.lapTiming = nil
        #expect(try self.basis(entry).timing?.line == line)
        #expect(LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks) == .read)
        #expect(entry.lapTiming?.line == line)
        // The configuration's line, once it has one.
        entry.configuration = "Club"
        #expect(try self.basis(entry).circuitLine == line)
        let clubs = try FileTimingTests.line(at: 60)
        try files.save("Club", line: clubs)
        basis = try self.basis(entry)
        #expect(basis.circuitLine == clubs && basis.circuitConfiguration == "Club")
        // Its line gone, nothing says what timed an earlier build's.
        entry.lapTiming = nil
        entry.configuration = nil
        try files.save(line: clubs)
        #expect(try self.basis(entry).timing == nil)
        #expect(LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks) == .unreadable)
    }

    /// The laps the sheet counts while the line moves are the ones Done reads.
    @Test(arguments: [20, 45, 60, 100]) func thePreviewIsWhatIsRead(at index: Int) async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        var line = try FileTimingTests.line(at: index)
        line.ignoreFirstCrossings = index == 45 ? 1 : 0
        let basis = try basis(entry)
        // Its best lap left out, which is then not the best.
        let all = TimingPreview(of: basis.file, line: line, sectors: Self.gates, marks: [])
        entry.lapMarks = [LapMark(time: try #require(all.bestLap).lowerBound + 1, reason: .other)]
        let preview = TimingPreview(of: basis.file, line: line, sectors: Self.gates, marks: entry.lapMarks)
        try #require(retime(&entry, by: .own(line, sectors: Self.gates)) == .read)
        #expect(preview.laps == TimedLaps(of: entry) && preview.laps.best != all.laps.best)
        try expect(preview, isWhatIsReadOf: entry)
        // And for the file's own.
        try #require(retime(&entry, by: .file()) == .read)
        let own = TimingPreview(of: basis.file, line: nil, sectors: SectorSpec(), marks: entry.lapMarks)
        #expect(own.laps == TimedLaps(of: entry))
        try expect(own, isWhatIsReadOf: entry)
        let uncrossed = try FileTimingTests.uncrossed()
        #expect(
            TimingPreview(of: basis.file, line: uncrossed, sectors: SectorSpec(), marks: []) == TimingPreview())
    }

    /// The preview's best lap is the one the entry's file is read with, and is divided where that one's sectors
    /// end.
    func expect(_ preview: TimingPreview, isWhatIsReadOf entry: LogbookEntry) throws {
        let read = try files.read(entry)
        let lap = try #require(read.laps.first { $0.number == entry.bestLapNumber })
        let bestLap = try #require(preview.bestLap)
        #expect(bestLap.lowerBound == lap.start && bestLap.upperBound == lap.end)
        let sectors = try #require(entry.laps.first { $0.number == entry.bestLapNumber }?.sectors).compactMap(\.self)
        let ends = sectors.dropLast().reduce(into: [Double]()) { ends, seconds in
            ends.append((ends.last ?? lap.start) + seconds)
        }
        try #require(ends.count == preview.sectorTimes.count && !ends.isEmpty)
        for (shown, end) in zip(preview.sectorTimes, ends) { #expect(abs(shown - end) < 0.01, "\(shown) for \(end)") }
    }

    // MARK: - A line dragged on

    /// One overtaken is not worked out, and one under way stops at its next step.
    @Test func aPreviewOvertakenStops() async throws {
        let file = try ProjectCompiler.importData(at: FileTimingTests.counted, settings: DataInputSettings())
        let line = try FileTimingTests.line(at: 60)
        let previewer = TimingPreviewer()
        for _ in 0..<5 {
            let overtaken = Task {
                while !Task.isCancelled { await Task.yield() }
                return await previewer.preview(of: file, line: line, sectors: SectorSpec(), marks: [])
            }
            overtaken.cancel()
            #expect(await overtaken.value == nil)
        }
        #expect(await previewer.begun == 0)
        let last = await previewer.preview(of: file, line: line, sectors: SectorSpec(), marks: [])
        #expect(last == TimingPreview(of: file, line: line, sectors: SectorSpec(), marks: []))
        #expect(await previewer.begun == 1)
        // Overtaken once it is under way.
        let overtakenAtWork = TimingPreviewer { withUnsafeCurrentTask { $0?.cancel() } }
        let stopped = Task {
            await overtakenAtWork.preview(of: file, line: line, sectors: SectorSpec(), marks: [])
        }
        #expect(await stopped.value == nil)
        #expect(await overtakenAtWork.begun == 1)
        for steps in 0..<3 {
            var asked = 0
            let made = TimingPreview.make(of: file, line: line, sectors: SectorSpec(), marks: []) {
                asked += 1
                return asked > steps
            }
            #expect(made == nil && asked == steps + 1)
        }
    }

    /// Three laps of a circle and then a small one from the same place, as through the pits: no lap to be the best.
    @Test func aShortLapIsNotCounted() throws {
        var times: [Double] = []
        var latitudes: [Double] = []
        var longitudes: [Double] = []
        var distances: [Double] = []
        for (lap, radius) in [200.0, 200, 200, 40, 200].enumerated() {
            for step in 0..<100 {
                // Clockwise from the west side, where every circle touches the line heading north.
                let angle = Double(step) / 100 * 2 * .pi
                let (east, north) = (radius * (1 - cos(angle)), radius * sin(angle))
                times.append(Double(lap * 100 + step))
                latitudes.append(50 + north / 110_540)
                longitudes.append(6 + east / (111_320 * cos(50 * .pi / 180)))
                distances.append((distances.last ?? 0) + (step == 0 ? 0 : 2 * .pi * radius / 100))
            }
        }
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(role: .latitude, name: "latitude", unit: .degrees, times: times, values: latitudes),
                Channel(role: .longitude, name: "longitude", unit: .degrees, times: times, values: longitudes),
                Channel(role: .distance, name: "distance", unit: .meters, times: times, values: distances),
            ])
        let line = LapLineSpec(latitude: 50.00001, longitude: 6, headingDegrees: 0)
        let preview = TimingPreview(of: session, line: line, sectors: SectorSpec(), marks: [])
        #expect(preview.laps.count == 3 && (preview.laps.best ?? 0) > 95, "\(preview.laps)")
    }

}

// MARK: - Another configuration (#983)

extension RetimingTests {

    @Test func filedUnderAnotherConfigurationItIsTimedByThatOnesLine() async throws {
        defer { files.forget() }
        let (usual, clubs) = (try FileTimingTests.line(at: 20), try FileTimingTests.line(at: 60))
        try files.save(line: usual)
        var entry = try await files.add(files.lapless())
        try files.save("Club", line: clubs, sectors: Self.gates)
        // Whether or not it was noted what timed it.
        for noted in [true, false] {
            var filed = entry
            if !noted { filed.lapTiming = nil }
            let outcome = LogbookReferences.file(
                &filed, underConfiguration: "Club", through: mappings, tracks: tracks)
            #expect(outcome == .read && filed.configuration == "Club")
            #expect(filed.lapTiming == .circuit(clubs, configuration: "Club", sectors: Self.gates))
            #expect(try filed.laps.map(\.seconds) == FileTimingTests.seconds(of: files.lapless(), by: clubs))
            // And back, by the configuration it is filed under now.
            if !noted { filed.lapTiming = nil }
            #expect(LogbookReferences.file(&filed, underConfiguration: nil, through: mappings, tracks: tracks) == .read)
            #expect(filed.laps == entry.laps && filed.lapTiming == entry.lapTiming)
        }
        // Without a line, or with one it does not cross, it keeps its laps and what timed them.
        for line in [nil, try FileTimingTests.uncrossed()] {
            try files.save("Club", line: line)
            var filed = entry
            filed.lapTiming = nil
            let outcome = LogbookReferences.file(
                &filed, underConfiguration: "Club", through: mappings, tracks: tracks)
            #expect(outcome == (line == nil ? .nothingToDo : .unreadable) && filed.configuration == "Club")
            #expect(filed.laps == entry.laps && filed.lapTiming?.line == usual)
            #expect(try filed.timesLapsAlike(files.read(filed)))
        }
        // Its file away, it is filed there all the same.
        entry.file.path = "/nowhere/gone.csv"
        entry.file.bookmark = nil
        let laps = entry.laps
        #expect(
            LogbookReferences.file(&entry, underConfiguration: "Club", through: mappings, tracks: tracks) != .read)
        #expect(entry.configuration == "Club" && entry.laps == laps)
    }

    @Test func aSessionTimedByItsFileOrItsOwnLineStaysSo() async throws {
        defer { files.forget() }
        try files.save("Club", line: try FileTimingTests.line(at: 60))
        var entry = try await files.add(FileTimingTests.counted)
        let first = try #require(entry.lapTiming)
        for timing in [first, .own(try FileTimingTests.line(at: 100))] {
            try #require(retime(&entry, by: timing) == .read)
            var filed = entry
            #expect(!filed.mayBeTimedByItsCircuit)
            let outcome = LogbookReferences.file(
                &filed, underConfiguration: "Club", through: mappings, tracks: tracks)
            #expect(outcome == .nothingToDo && filed.laps == entry.laps && filed.lapTiming == entry.lapTiming)
        }
    }

    /// Runs have a start and a finish of their own (#552): nothing but the driver's choice of laps (`RunTimingTests`)
    /// times them another way, a configuration or its circuit's line neither.
    @Test func runsAreLeftAlone() async throws {
        defer { files.forget() }
        var entry = try await files.add(RunImportTests.vbo)
        try #require(entry.isRuns)
        let before = entry
        #expect(
            LogbookReferences.file(&entry, underConfiguration: "Club", through: mappings, tracks: tracks)
                == .nothingToDo)
        #expect(entry.runLines == before.runLines && entry.laps == before.laps && entry.course == before.course)
        // On a course it has no circuit's line at all. On none, and noted as timed by a line its circuit has moved since,
        // it would be timed again but for being in runs.
        let now = try #require(before.runLines).start
        entry = before
        (entry.circuitID, entry.course) = ("made-up", nil)
        var was = now
        was.longitude += 0.0003
        entry.lapTiming = .circuit(was)
        try tracks.save(
            TrackDefinition(
                circuitID: "made-up", name: "Lot 4", latitude: now.latitude, longitude: now.longitude, startFinish: now)
        )
        let noted = entry
        #expect(LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks) == .nothingToDo)
        #expect(entry == noted)
        entry.runLines = nil
        #expect(
            LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks) != .nothingToDo,
            "Nothing but the runs held it back")
        entry = before
        #expect(LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks) == .nothingToDo)
        #expect(entry == before && !entry.mayBeTimedByItsCircuit)
    }

    /// An earlier build's session is noted what timed it, with nothing else on it changed, its date neither.
    @MainActor @Test func lookingForWhatTimedItNotesThatAlone() async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        let noted = entry.lapTiming
        entry.lapTiming = nil
        try files.logbook.save(entry)
        let before = try #require(files.logbook.entry(id: entry.id))
        try #require(before.lapTiming == nil)
        let (logbook, tracks) = (files.logbook, tracks)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        let written = await writer.write(entry.id, keepingModified: true) { entry, mappings, tracks in
            LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks)
        }
        var expected = before
        expected.lapTiming = noted
        #expect(written.outcome == .read && logbook.entry(id: entry.id) == expected)
    }

    /// Why nothing was written is told apart from a file that cannot be read.
    @MainActor @Test func theWriterSaysWhyItGaveUp() async throws {
        defer { files.forget() }
        let entry = try await files.add(FileTimingTests.counted)
        let (logbook, tracks, own) = (files.logbook, tracks, SessionTiming.own(try FileTimingTests.line(at: 60)))
        var asked = 0
        // Another mapping each time it is asked for.
        let changing = LogbookFigureWriter(
            logbook: { logbook },
            mappings: {
                asked += 1
                let rows = ["speed": AttributeMapping(source: "column \(asked)")]
                return LogbookMappings(allSessions: AttributeMappingTable(rows))
            }, tracks: { tracks })
        let read: LogbookFigureWriter.Read = { entry, _, tracks in
            LogbookReferences.retime(&entry, by: own, through: LogbookMappings(), tracks: tracks)
        }
        let overtaken = await changing.write(entry.id, keepingModified: false, withLaps: true, read)
        #expect(overtaken.outcome == .missing && overtaken.notWritten == .overtaken && overtaken.replaced == nil)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        var gone = entry
        gone.file.path = "/nowhere/gone.csv"
        gone.file.bookmark = nil
        try logbook.save(gone)
        let unread = await writer.write(entry.id, keepingModified: false, withLaps: true, read)
        #expect(unread.outcome == .missing && unread.notWritten == nil)
        try logbook.save(entry)
        // The Logbook's own folder cannot be written in.
        let folders =
            [logbook.directory]
            + (try FileManager.default.subpathsOfDirectory(
                atPath: logbook.directory.path)).map { logbook.directory.appending(path: $0) }
            .filter(\.hasDirectoryPath)
        func set(_ permissions: Int) throws {
            for folder in folders {
                try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.path)
            }
        }
        try set(0o555)
        let unsaved = await writer.write(entry.id, keepingModified: false, withLaps: true, read)
        try set(0o755)
        #expect(unsaved.notWritten == .notSaved && unsaved.replaced == nil)
        #expect(logbook.entry(id: entry.id)?.lapTiming == entry.lapTiming)
    }

    /// Written by the one writer, with the configuration the driver chose, whatever else was edited meanwhile,
    /// and with what it was for a step of Undo.
    @MainActor @Test func theWriterMakesTheEditWithTheLaps() async throws {
        defer { files.forget() }
        try files.save(line: try FileTimingTests.line(at: 20))
        try files.save("Club", line: try FileTimingTests.line(at: 60))
        let entry = try await files.add(files.lapless())
        let (logbook, tracks, mappings) = (files.logbook, tracks, mappings)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks })
        let before = try #require(logbook.entry(id: entry.id))
        let written = await writer.write(
            entry.id, keepingModified: false, withLaps: true, also: { $0.configuration = "Club" },
            { entry, mappings, tracks in
                LogbookReferences.file(&entry, underConfiguration: "Club", through: mappings, tracks: tracks)
            })
        let kept = try #require(logbook.entry(id: entry.id))
        #expect(written.outcome == .read && written.replaced == before)
        #expect(kept.configuration == "Club" && kept.lapTiming?.configuration == "Club" && kept.laps != before.laps)
        #expect(LogbookEditName.of(before, kept) == "Change Configuration")
        // Nothing to write, nothing replaced.
        let again = await writer.write(entry.id, keepingModified: false, withLaps: true) { _, _, _ in .nothingToDo }
        #expect(again.replaced == nil)
    }
}
