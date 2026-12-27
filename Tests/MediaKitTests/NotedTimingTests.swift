import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A session is read back by what is noted to have timed it, wherever its circuit's line is by then, and one
/// of an earlier build has that noted when its file is next read (#934).
@Suite("A session is read back by what timed it (#934)", .serialized)
struct NotedTimingTests {
    let made = FileTimingTests()
    var logbook: Logbook { made.logbook }
    var tracks: TrackLibrary { made.tracks }
    let mappings = LogbookMappings()

    /// The fixture without its logger's laps, timed by the circuit's line as it was then.
    func added() async throws -> LogbookEntry {
        try made.save(line: try FileTimingTests.line(at: 20))
        let entry = try await made.add(try made.lapless())
        try #require(entry.lapTiming?.source == .circuit && entry.completeLapCount > 1 && !entry.corners.isEmpty)
        return entry
    }

    /// `entry` as an earlier build keeps it.
    func forgotten(_ entry: LogbookEntry) throws -> LogbookEntry {
        var entry = entry
        entry.lapTiming = nil
        try logbook.save(entry)
        return try #require(logbook.entry(id: entry.id))
    }

    @MainActor func writer() -> LogbookFigureWriter {
        let (logbook, mappings, tracks) = (logbook, mappings, tracks)
        return LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks })
    }

    // MARK: - Noted

    @Test(arguments: LineTimedSessionTests.Line.allCases)
    func itHasItsLapsWhateverBecameOfTheLine(line: LineTimedSessionTests.Line) async throws {
        defer { made.forget() }
        let entry = try await added()
        let asAdded = try made.read(entry)
        switch line {
        case .kept: break
        case .moved: try made.save(line: try FileTimingTests.line(at: 60))
        case .removed: try made.save(line: nil)
        }
        let read = try made.read(entry)
        #expect(read.laps == asAdded.laps && entry.timesLapsAlike(read))
        #expect(LapsUnavailable(entry, readAs: read) == nil)
        // Nor is another line one to wait for.
        #expect(LogbookReferences.lapLines(for: entry, in: tracks) == LapLines(own: entry.lapTiming?.line))
        // Its figures are all read for another mapping, and none left behind.
        var mapped = entry
        let metres = LogbookMappings(allSessions: LogbookMappingReadingTests.metres)
        #expect(LogbookReferences.readFigures(of: &mapped, through: metres, tracks: tracks) == .read)
        #expect(mapped.lapFiguresBehind == nil && mapped.lapTiming == entry.lapTiming)
        #expect(mapped.laps.map(\.seconds) == entry.laps.map(\.seconds))
        #expect(mapped.corners.map(\.minimumSpeed) != entry.corners.map(\.minimumSpeed))
    }

    /// The file counts laps and the driver has chosen a line for it: the file's are not read back.
    @Test func aLineOfItsOwnGoesBeforeTheLapsOfTheFile() async throws {
        defer { made.forget() }
        var entry = try await made.add(FileTimingTests.counted)
        let (own, asCounted) = (try FileTimingTests.line(at: 60), entry.laps.map(\.seconds))
        entry.lapTiming = .own(own, sectors: SectorSpec(count: 4))
        let read = try made.read(entry)
        #expect(try read.laps.listed.map(\.duration) == FileTimingTests.seconds(of: FileTimingTests.counted, by: own))
        #expect(read.laps.listed.map(\.duration) != asCounted && read.sectors?.count == 4)
    }

    /// Read while the driver gives the session another line: the reading is of the one before.
    @MainActor @Test func aReadingOfTheTimingBeforeIsNotWritten() async throws {
        defer { made.forget() }
        let entry = try await added()
        let (logbook, once) = (logbook, LogbookMappingReadingTests.Once())
        let own = SessionTiming.own(try FileTimingTests.line(at: 60))
        let written = await writer().write(entry.id, keepingModified: false, withLaps: true) {
            figures, mappings, tracks in
            once {
                var changed = entry
                changed.lapTiming = own
                try? logbook.save(changed)
            }
            guard let session = LogbookReferences.load(figures, through: mappings, tracks: tracks) else {
                return .missing
            }
            figures.readLaps(of: session)
            return .read
        }
        #expect(once.runs == 2 && written.entry?.lapTiming == own)
        let line = try #require(own.line)
        let expected = try FileTimingTests.seconds(of: try made.lapless(), by: line)
        #expect(written.entry?.laps.map(\.seconds) == expected)
    }

    // MARK: - Not noted yet

    enum Reader: CaseIterable { case corners, figures, missing, mapping }

    @Test(arguments: Reader.allCases) @MainActor
    func whatTimedAnEarlierEntryIsNotedWhenItIsNextRead(reader: Reader) async throws {
        defer { made.forget() }
        let added = try await added()
        var due = try forgotten(added)
        (due.gpsMeasurement, due.figuresMeasurement) = (0, 0)
        due.figuresMappingKey = reader == .mapping ? "another" : nil
        try logbook.save(due)
        let written = await writer().write(due.id, keepingModified: true) { entry, mappings, tracks in
            switch reader {
            case .corners: LogbookReferences.readCorners(of: &entry, through: mappings, tracks: tracks)
            case .figures: LogbookReferences.readFiguresAgain(of: &entry, through: mappings, tracks: tracks)
            case .missing:
                LogbookReferences.readWhatIsMissing(of: &entry, held: nil, through: mappings, tracks: tracks)
            case .mapping: LogbookReferences.readFigures(of: &entry, through: mappings, tracks: tracks)
            }
        }
        #expect(written.outcome == .read)
        let kept = try #require(logbook.entry(id: due.id))
        #expect(kept.lapTiming == added.lapTiming && kept.laps.map(\.seconds) == added.laps.map(\.seconds))
    }

    /// Whose line it was: the circuit's or its configuration's.
    @Test func theLineNotedIsTheOneThatTimesItsLaps() async throws {
        defer { made.forget() }
        var entry = try forgotten(try await added())
        entry.configuration = "Club"
        let line = try FileTimingTests.line(at: 20)
        func noted() -> SessionTiming? {
            var read = entry
            _ = LogbookReferences.readCorners(of: &read, through: mappings, tracks: tracks)
            return read.lapTiming
        }
        try made.save("Club", line: try FileTimingTests.line(at: 60))
        #expect(noted() == .circuit(line, sectors: SectorSpec()))
        try made.save("Club", line: line)
        try made.save(line: try FileTimingTests.line(at: 60))
        #expect(noted() == .circuit(line, configuration: "Club", sectors: SectorSpec()))
        // Neither times them: nothing is said, and the session stays as it was.
        try made.save("Club", line: nil)
        #expect(noted() == nil)
    }

    @Test func theLapsOfAFileAreNotedToBeItsOwn() async throws {
        defer { made.forget() }
        // One whose first lap an earlier build called partial, which the driver has read again (#498).
        var entry = try forgotten(try await made.add(FileTimingTests.counted))
        entry.laps[0].isComplete = false
        entry.lapMeasurement = 1
        try #require(entry.needsLapReading)
        #expect(LogbookReferences.readLapsAgain(of: &entry, through: mappings, tracks: tracks) == .read)
        #expect(entry.lapTiming == .file(sectors: SectorSpec()))
    }

    /// A build that does not know of the note leaves it out of what it saves: the gate is found again.
    @Test func aSessionTimedByItsGateIsReadBackWithNothingNoted() async throws {
        defer { made.forget() }
        try made.save(line: try FileTimingTests.line(at: 20))
        var entry = try forgotten(try await made.add(FileTimingTests.gated))
        #expect(entry.timesLapsAlike(try made.read(entry)))
        #expect(LogbookReferences.readCorners(of: &entry, through: mappings, tracks: tracks) == .read)
        // Split by the file's gate when it was added, which that build's note did not outlive.
        #expect(entry.lapTiming == .file() && entry.sectorCount == 2)
    }

    /// The gate comes with the file, and is found without a track library.
    @Test func aGateNeedsNoTrackLibrary() async throws {
        defer { made.forget() }
        let entry = try await made.add(FileTimingTests.gated)
        for entry in [entry, try forgotten(entry)] {
            let read = LogbookReferences.load(entry, through: mappings, tracks: nil)
            #expect(read.map(entry.timesLapsAlike) == true)
        }
    }

    /// Its circuit has had other sectors since: they are not taken for a session that was added before.
    @Test func anEarlierSessionStaysAtThreeEqualSectors() async throws {
        defer { made.forget() }
        let added = try await added()
        try #require(added.sectorCount == 3)
        try made.save(line: try FileTimingTests.line(at: 20), sectors: SectorSpec(count: 5))
        var entry = try forgotten(added)
        #expect(try made.read(entry).sectors?.count == 3)
        entry.figuresMappingKey = "another"
        #expect(LogbookReferences.readFigures(of: &entry, through: mappings, tracks: tracks) == .read)
        #expect(entry.sectorCount == 3 && entry.laps == added.laps)
        #expect(entry.lapTiming?.sectors == SectorSpec())
    }

    /// It came from a video that cut its laps by two gates, which are three sectors as well. A reading of its
    /// corners alone leaves those, and says nothing of them; one of its figures puts three equal ones there.
    @Test(arguments: [Reader.corners, .figures, .mapping])
    func theSectorsOfAVideoAreNotNotedAsEqualOnes(reader: Reader) throws {
        defer { made.forget() }
        let line = try FileTimingTests.line(at: 20)
        try made.save(line: line)
        let url = try made.lapless()
        let gates = SectorSpec(mode: .manual, lines: try [100, 200].map { try FileTimingTests.line(at: $0) })
        var settings = DataInputSettings(lapLine: line)
        settings.sectors = gates
        let session = try ProjectCompiler.importData(at: url, settings: settings)
        let circuit = try #require(CircuitCatalog.identify(session)).circuit.id
        var entry = try ProjectLogbook.enter(.init(url: url, session: session, circuitID: circuit), into: logbook).entry
        let cut = entry.laps.map(\.sectors)
        try #require(entry.sectorCount == 3 && entry.lapTiming == nil && entry.bestSectors.allSatisfy { $0 != nil })
        switch reader {
        case .corners: _ = LogbookReferences.readCorners(of: &entry, through: mappings, tracks: tracks)
        case .mapping:
            entry.figuresMappingKey = "another"
            LogbookReferences.readFigures(of: &entry, through: mappings, tracks: tracks)
        default:
            entry.figuresMeasurement = 0
            _ = LogbookReferences.readFiguresAgain(of: &entry, through: mappings, tracks: tracks)
        }
        #expect(entry.sectorCount == 3 && (entry.laps.map(\.sectors) == cut) == (reader == .corners))
        #expect(entry.lapTiming == .circuit(line, sectors: reader == .corners ? nil : SectorSpec()))
    }

    // MARK: - Videos

    /// A video is read against a session as it always was: with the laps of its file and three sectors, so a
    /// saved one draws what it drew.
    @Test func aVideoReadsASessionAsItDid() async throws {
        defer { made.forget() }
        let entry = try await added()
        func forVideo(_ entry: LogbookEntry) throws -> TelemetrySession {
            try #require(
                LogbookReferences.loadForVideo(entry, mapping: AttributeMappingTable(), numberedChannels: false))
        }
        #expect(try forVideo(entry).laps.isEmpty)
        var counted = try LogbookEntry.make(
            session: FormatDetector.importSession(at: FileTimingTests.counted), file: FileTimingTests.counted,
            importerID: "racerender-csv", circuitID: entry.circuitID)
        let before = try forVideo(counted)
        counted.lapTiming = .own(try FileTimingTests.line(at: 60), sectors: SectorSpec(count: 5))
        let after = try forVideo(counted)
        #expect(!after.laps.isEmpty && after.laps == before.laps && after.sectors == before.sectors)
    }
}
