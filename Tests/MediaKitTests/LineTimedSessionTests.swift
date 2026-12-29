import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #981: a file with no laps of its own is timed by its circuit's line when it is added, and has those
/// laps whenever the Logbook reads it again; where no line times them any more, what is kept of them
/// stays. The sessions here are an earlier build's, which did not note the line; one that has it noted is in
/// `FileTimingTests` (#934).
@Suite("A session timed by its circuit's line is read back with its laps (#981)", .serialized)
struct LineTimedSessionTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "line-timed-\(UUID().uuidString)")
    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }
    var tracks: TrackLibrary { TrackLibrary(directory: directory.appending(path: "Tracks")) }
    let mappings = LogbookMappings()

    /// The positions of the fixture the laps are timed at when it is added, and another it crosses.
    static let there = 20
    static let elsewhere = 60

    /// What became of the line since the session was added.
    enum Line: CaseIterable { case kept, moved, removed }

    /// The session as its file is.
    func file() throws -> TelemetrySession {
        try FormatDetector.importSession(at: directory.appending(path: "phone.csv"))
    }

    /// The circuit's definition, or its `configuration`'s, with the line at position `index` of the fixture.
    func save(lineAt index: Int?, configuration: String? = nil, turns: [TurnName] = [], byHand: Bool = false) throws {
        let session = try file()
        let circuit = try #require(CircuitCatalog.identify(session)).circuit
        let (latitude, longitude) = try (#require(session[.latitude]), #require(session[.longitude]))
        try tracks.save(
            TrackDefinition(
                circuitID: circuit.id, configuration: configuration, name: circuit.name, latitude: circuit.latitude,
                longitude: circuit.longitude,
                startFinish: index.map { LapLineSpec(latitude: latitude.values[$0], longitude: longitude.values[$0]) },
                turnNames: turns, turnsSetByHand: byHand))
    }

    func change(_ line: Line, turns: [TurnName] = []) throws {
        switch line {
        case .kept: try save(lineAt: Self.there, turns: turns)
        case .moved: try save(lineAt: Self.elsewhere, turns: turns)
        case .removed: try save(lineAt: nil, turns: turns)
        }
    }

    /// The fixture without its logger's laps, added to the Logbook and timed by the circuit's line.
    func added() async throws -> LogbookEntry {
        let url = try LogbookMappingReadingTests.lapless(in: directory)
        try #require(try FormatDetector.importSession(at: url).laps.isEmpty)
        try save(lineAt: Self.there)
        _ = await TrackDayImport.run([url], into: logbook, tracks: tracks)
        var entry = try #require(logbook.entries().first)
        // As an earlier build kept it: without a word of what timed it (#934).
        entry.lapTiming = nil
        try logbook.save(entry)
        // With the date it was saved, which is on the file.
        entry = try #require(logbook.entry(id: entry.id))
        try #require(entry.completeLapCount > 1 && !entry.corners.isEmpty && entry.grip != nil)
        try #require(entry.laps.contains { $0.topSpeed != nil })
        return entry
    }

    func names(_ prefix: String, _ entry: LogbookEntry) throws -> [TurnName] {
        let session = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        let best = try #require(LapDeltas.sessionBest(in: session))
        let corners = CornerDetector.corners(of: try #require(LapProfile(lap: best, in: session)))
        return corners.enumerated().compactMap { TurnName(label: "\(prefix)\($0.offset + 1)", corner: $0.element) }
    }

    /// `read` as the app does it, through the one writer.
    @MainActor func write(_ entry: LogbookEntry, _ read: @escaping LogbookFigureWriter.Read) async throws
        -> (outcome: MappingReadingQueue.Outcome, entry: LogbookEntry)
    {
        let (logbook, mappings, tracks) = (logbook, mappings, tracks)
        let written = await LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks })
            .write(entry.id, keepingModified: false, read)
        return (written.outcome, try #require(logbook.entry(id: entry.id)))
    }

    // MARK: - Reading it

    @Test(arguments: Line.allCases) func itHasItsLapsWhileALineTimesThem(line: Line) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        try change(line)
        let session = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        #expect(entry.timesLapsAlike(session) == (line == .kept))
        // Never with other laps than the Logbook shows.
        #expect(session.laps.isEmpty == (line != .kept))
        #expect(entry.listsLaps(missingFrom: session) == (line != .kept))
        #expect(LogbookReferences.profile(of: entry, lap: nil, session: session) != nil || line != .kept)
    }

    /// The circuit's line is tried, and its configuration's: told apart by which of the two is where the
    /// laps were timed.
    @Test func theLineOfTheConfigurationOrOfTheCircuitTimesIt() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        entry.configuration = "Club"
        func timed() -> Bool {
            LogbookReferences.load(entry, through: mappings, tracks: tracks).map(entry.timesLapsAlike) ?? false
        }
        // The circuit's, as when the file was added: the configuration is not kept, has no line, has another.
        #expect(timed())
        try save(lineAt: nil, configuration: "Club")
        #expect(timed())
        #expect(LogbookReferences.lapLines(for: entry, in: tracks).own == nil)
        try save(lineAt: Self.elsewhere, configuration: "Club")
        #expect(timed())
        // The configuration's, the circuit's being another.
        try save(lineAt: Self.elsewhere)
        #expect(!timed(), "neither is the line that timed it")
        #expect(LogbookReferences.lapLines(for: entry, in: tracks).inOrder.count == 1, "one line twice is one")
        try save(lineAt: Self.there, configuration: "Club")
        #expect(timed())
        let lines = LogbookReferences.lapLines(for: entry, in: tracks)
        #expect(lines.inOrder == [lines.circuit, lines.own].compactMap(\.self) && lines.inOrder.count == 2)
    }

    @Test func aFileThatCountsItsOwnLapsIsNotTimedByTheLine() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await added()
        let own = try FormatDetector.importSession(at: ConfigurationImportTests.csv)
        let circuit = try #require(CircuitCatalog.identify(own)).circuit
        let entry = try LogbookEntry.make(
            session: own, file: ConfigurationImportTests.csv, importerID: "racerender-csv", circuitID: circuit.id)
        let read = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        #expect(!read.laps.isEmpty && read.laps == own.laps)
    }

    @Test func twoCarsAreComparedAndTheirCornersNumbered() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        func compared() -> CarVersusCar? {
            CarVersusCar.make(
                first: entry, firstCar: "Red", second: entry, secondCar: "Blue", through: mappings, tracks: tracks)
        }
        let comparison = try #require(compared())
        #expect(comparison.first.profile.duration == comparison.second.profile.duration)
        // Turns set by hand would be other corners, and other figures than the comparison has shown.
        try save(lineAt: Self.there, turns: Array(try names("T", entry).dropFirst()), byHand: true)
        #expect(compared()?.sentences == comparison.sentences)
        try change(.moved)
        #expect(compared() == nil)
    }

    @Test func itsLapsMeasureTheCircuitsEdges() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        let sessions = try #require(EdgeMeasurementPlan.sessions(at: LogbookFilter.circuitKey(of: entry), in: [entry]))
        let reading = EdgeMeasurement.Laps.read(sessions) {
            LogbookReferences.load($0, through: mappings, tracks: tracks)
        }
        guard case .success? = reading.laps else {
            Issue.record("no laps: \(String(describing: reading.laps))")
            return
        }
    }

    @Test func aLapIsLeftOut() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        let session = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        let (best, times) = (try #require(entry.bestLapNumber), entry.laps.map(\.seconds))
        let marked = entry.markLap(best, as: .traffic, in: session)
        #expect(marked && entry.bestLapNumber != best && entry.laps.map(\.seconds) == times)
    }

    // MARK: - The figures it has

    @Test(arguments: Line.allCases) func itsCornersOutliveNameTurns(line: Line) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        try change(line, turns: try names("T", entry))
        let written = try await write(entry) { LogbookReferences.readCorners(of: &$0, through: $1, tracks: $2) }
        if line == .kept {
            #expect(written.outcome == .read)
            #expect(written.entry.corners.map(\.minimumSpeed) == entry.corners.map(\.minimumSpeed))
            #expect(written.entry.corners.allSatisfy { $0.label.hasPrefix("T") })
        } else {
            #expect(written.outcome == .unreadable && written.entry == entry)
        }
    }

    /// The Grip row names other turns than the circuit's now, and is read again by itself.
    @Test(arguments: Line.allCases) func itsGripOutlivesNameTurns(line: Line) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        try change(line, turns: try names("T", entry))
        try #require(entry.gripNamesOtherTurns(than: LogbookReferences.definition(for: entry, in: tracks)))
        let written = try await write(entry) { LogbookReferences.readFiguresAgain(of: &$0, through: $1, tracks: $2) }
        #expect(written.entry.grip?.envelope == entry.grip?.envelope)
        #expect(written.outcome == (line == .kept ? .read : .unreadable))
        #expect((written.entry == entry) == (line != .kept))
    }

    /// Kept by an earlier build, so read again: by itself, and when the session is next shown — then from
    /// the session the Logbook holds, too, which may have been read without its laps.
    enum Reader: CaseIterable { case again, missing, missingFromHeld }

    @Test(arguments: Line.allCases, Reader.allCases)
    func figuresOfAnEarlierBuildAreReadAgainOrKept(line: Line, reader: Reader) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        var old = entry
        old.topSpeed = 1
        for index in old.laps.indices { old.laps[index].topSpeed = 2 }
        (old.figuresMeasurement, old.gpsMeasurement, old.gripMeasurement, old.gps) = (0, 0, 3, nil)
        try logbook.save(old)
        try change(line)
        let held = reader == .missingFromHeld ? LogbookReferences.load(old, through: mappings, tracks: tracks) : nil
        let written = try await write(old) { figures, mappings, tracks in
            reader == .again
                ? LogbookReferences.readFiguresAgain(of: &figures, through: mappings, tracks: tracks)
                : LogbookReferences.readWhatIsMissing(of: &figures, held: held, through: mappings, tracks: tracks)
        }
        #expect(written.outcome == .read)
        // What belongs to no lap is read whatever became of the line.
        #expect(written.entry.topSpeed == entry.topSpeed && written.entry.gps == entry.gps)
        #expect(written.entry.laps.map(\.seconds) == entry.laps.map(\.seconds))
        #expect(written.entry.bestLap == entry.bestLap && written.entry.corners == entry.corners)
        if line == .kept {
            #expect(written.entry.laps == entry.laps && written.entry.grip == entry.grip)
            #expect(!written.entry.needsGripReading && !written.entry.needsFigureReading)
        } else {
            #expect(written.entry.laps == old.laps && written.entry.grip == old.grip)
            #expect(written.entry.needsGripReading, "nothing says it was read")
            #expect(written.entry.figuresMeasurement == 0)
        }
    }

    /// Not one the app would read the laps of again, whose first is lap 0; held to it all the same.
    @Test func lapsThatAreNotFoundAreNotTakenAway() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        #expect(entry.laps.first?.number == 0)
        entry.laps.removeFirst()
        entry.laps[0].isComplete = false
        entry.lapMeasurement = 1
        try #require(entry.needsLapReading)
        let before = entry
        let outcome = LogbookReferences.readLapsAgain(of: &entry, through: mappings, tracks: tracks)
        #expect(outcome == .unreadable && entry == before)
    }

    /// Figures left behind by a change of mapping are due once either line is another.
    @Test func figuresLeftBehindAreDueWhenTheCircuitsLineIsPutBack() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        entry.configuration = "Club"
        try save(lineAt: nil, configuration: "Club")
        try change(.moved)
        let metres = LogbookMappings(allSessions: LogbookMappingReadingTests.metres)
        #expect(LogbookReferences.readFigures(of: &entry, through: metres, tracks: tracks) == .read)
        #expect(entry.lapFiguresBehind != nil)
        #expect(LogbookReferences.dueForMapping(in: [entry], through: metres, tracks: tracks).isEmpty)
        try change(.kept)
        #expect(LogbookReferences.dueForMapping(in: [entry], through: metres, tracks: tracks).count == 1)
        #expect(LogbookReferences.readFigures(of: &entry, through: metres, tracks: tracks) == .read)
        #expect(entry.lapFiguresBehind == nil)
    }

    // MARK: - Videos

    /// A video read against a lap of such a session, or against it as the personal best, has drawn without
    /// it, and goes on doing so: opening a saved video never changes how it renders (#933 decides for new ones).
    /// One whose data follows the Logbook's mapping has that of the session, and no more.
    @Test(arguments: [nil, AttributeMappingTable(), LogbookMappingReadingTests.metres])
    func aVideoDrawsWithoutTheLineAsItDid(following copy: AttributeMappingTable?) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let best = try await added()
        if let copy { try logbook.changeMappings([.init(at: .session(best.id), rows: copy.rows)]) }
        let read = LogbookReferences.loadForVideo(
            best, as: SessionReading(mapping: copy ?? .init(), processing: .init()), numberedChannels: false)
        #expect(read?.laps.isEmpty == true)
        var settings = DataInputSettings()
        settings.logbookMapping = copy
        settings.circuitID = best.circuitID
        let data = Input(
            label: "d", source: MediaReference(path: ConfigurationImportTests.csv.path), kind: .data(settings))
        let timer = DisplayObject(
            label: "D", inputID: data.id, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        var project = Project(inputs: [data], displayObjects: [timer])
        project.coaching = CoachingSettings(dataInputID: data.id, reference: .logbook(entryID: best.id, lap: nil))
        let location = ProjectLocation(directory.appending(path: "x.onboardproj"))
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook.directory) {
            let loaded = try await ProjectCompiler.load(
                project, location: location, globalAttributeMappings: AttributeMappingTable())
            #expect(loaded.problems.isEmpty && loaded.personalBests.isEmpty)
            let drawn = CoachingTracks.make(for: project, sessions: loaded.sessions, previous: nil)[data.id]
            project.coaching = CoachingSettings(dataInputID: data.id, reference: .sessionBest)
            let own = CoachingTracks.make(for: project, sessions: loaded.sessions, previous: nil)[data.id]
            #expect(drawn != nil && drawn?.referencePhrase == own?.referencePhrase)
            #expect(drawn?.reference.elapsed == own?.reference.elapsed)
        }
    }
}

extension LineTimedSessionTests {
    /// Such a session's laps are not in a video, so following the Logbook's mapping changes none of them, and
    /// the question whether to follow does not name it (#933). One whose logger timed it is named.
    @Test(arguments: [true, false])
    func followingChangesNoLapThatAVideoDoesNotHave(timedByTheLine: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var best = try await added()
        if !timedByTheLine {
            // The same session, with the file that has its laps.
            best.file.path = ConfigurationImportTests.csv.path
            best.file.bookmark = nil
            try logbook.save(best)
        }
        var settings = DataInputSettings()
        settings.circuitID = best.circuitID
        // Its own bytes, or it would be the session with the personal best itself.
        let own = directory.appending(path: "own.csv")
        try (Data(contentsOf: ConfigurationImportTests.csv) + Data("\n".utf8)).write(to: own)
        let data = Input(label: "d", source: MediaReference(path: own.path), kind: .data(settings))
        let timer = DisplayObject(
            label: "D", inputID: data.id, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        let callout = DisplayObject(
            label: "C", inputID: data.id, frame: .full, kind: .cornerCallout(CornerCalloutParams()))
        for object in [timer, callout] {
            var project = Project(inputs: [data], displayObjects: [object])
            project.coaching = CoachingSettings(
                dataInputID: data.id, reference: .logbook(entryID: best.id, lap: nil))
            try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook.directory) {
                let loaded = try await ProjectCompiler.load(
                    project, location: ProjectLocation(directory.appending(path: "x.onboardproj")),
                    globalAttributeMappings: AttributeMappingTable())
                #expect(loaded.problems.isEmpty)
                let anew = loaded.lapsReadAnew(ifFollows: data.id) { _ in [LogbookMappingReadingTests.metres] }
                #expect(anew == (timedByTheLine ? [] : [best.id]), "\(object.label)")
            }
        }
    }
}

// MARK: - Which line, and why none

extension LineTimedSessionTests {
    /// Two lines a hand apart time the laps alike. The circuit's is the one that timed them when the file was
    /// added, so its laps begin where they did, and their corners and sectors are the same.
    @Test func ofTwoLinesThatTimeItAlikeTheCircuitsIsUsed() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        let asAdded = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        let session = try file()
        let (latitude, longitude) = try (#require(session[.latitude]), #require(session[.longitude]))
        // Five thousandths of a second further on.
        let step = 0.005 / (latitude.times[Self.there + 1] - latitude.times[Self.there])
        func along(_ values: [Double]) -> Double {
            values[Self.there] + (values[Self.there + 1] - values[Self.there]) * step
        }
        let circuit = try #require(CircuitCatalog.identify(session)).circuit
        try tracks.save(
            TrackDefinition(
                circuitID: circuit.id, configuration: "Club", name: circuit.name, latitude: circuit.latitude,
                longitude: circuit.longitude,
                startFinish: LapLineSpec(latitude: along(latitude.values), longitude: along(longitude.values))))
        entry.configuration = "Club"
        let read = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        #expect(read.laps == asAdded.laps)
        // With the circuit's gone, the configuration's does, a little later.
        try change(.removed)
        let other = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        #expect(entry.timesLapsAlike(other) && other.laps != asAdded.laps)
    }

    /// As the app and `onboard coach` read it: a circuit nobody has saved has the line that ships.
    @Test func aLineThatShipsWithTheAppTimesIt() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        let nobodys = directory.appending(path: "Nobodys")
        let alone = LogbookReferences.load(entry, through: mappings, tracks: TrackLibrary(directory: nobodys))
        #expect(LapsUnavailable(entry, readAs: alone) == .notTimed)
        let shipped = TrackLibrary(directory: nobodys, builtIn: tracks.directory)
        let read = try #require(LogbookReferences.load(entry, through: mappings, tracks: shipped))
        #expect(entry.timesLapsAlike(read) && LapsUnavailable(entry, readAs: read) == nil)
    }

    /// Another mapping may read the distance from another channel, and find a lap too short that was not.
    @Test func aLapFoundCompleteOrNotDoesNotTakeTheLapsAway() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        entry.laps[1].isComplete.toggle()
        let read = try #require(LogbookReferences.load(entry, through: mappings, tracks: tracks))
        #expect(entry.timesLapsAlike(read) && !entry.listsLaps(missingFrom: read))
    }

    /// A line saved, or a configuration chosen, while the file was being read without the laps.
    @MainActor @Test func whoeverWaitsForItGetsItWithTheLineSavedMeanwhile() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        try change(.moved)
        var reads = 0
        func session() async -> TelemetrySession? {
            await LogbookReferences.readCurrent {
                (entry, SessionReading.asInTheFile)
            } lines: {
                LogbookReferences.lapLines(for: $0, in: tracks)
            } read: { entry, reading in
                reads += 1
                let lines = LogbookReferences.lapLines(for: entry, in: tracks)
                let read = LogbookReferences.load(
                    entry, as: reading, tracks: tracks)
                if reads == 1 { try? change(.kept) }
                return (read, read.flatMap { entry.listsLaps(missingFrom: $0) ? lines : nil })
            }
        }
        #expect(await session().map(entry.timesLapsAlike) == true && reads == 2)
        // One with its laps is not read again for a line, nor one without them for the same.
        #expect(await session() != nil && reads == 3)
        try change(.removed)
        #expect(await session()?.laps.isEmpty == true && reads == 4)
    }

    @Test func theLinesOfManySessionsAreThoseOfEach() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        var (club, elsewhere) = (entry, entry)
        (club.id, club.configuration) = (UUID(), "Club")
        (elsewhere.id, elsewhere.circuitID) = (UUID(), nil)
        try save(lineAt: Self.elsewhere, configuration: "Club")
        let all = [entry, club, elsewhere]
        let lines = LogbookReferences.lapLines(for: all, in: tracks)
        #expect(
            lines
                == Dictionary(
                    uniqueKeysWithValues: all.map { ($0.id, LogbookReferences.lapLines(for: $0, in: tracks)) }))
        #expect(lines[entry.id]?.circuit == nil && lines[entry.id]?.own == lines[club.id]?.circuit)
        #expect(lines[club.id]?.inOrder.count == 2 && lines[elsewhere.id] == LapLines())
    }

    /// Refused for good, the edges would not be measured once the line is put back.
    @Test func edgesAreNotRefusedForLapsNoLineTimes() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        let sessions = try #require(EdgeMeasurementPlan.sessions(at: LogbookFilter.circuitKey(of: entry), in: [entry]))
        let circuit = try #require(CircuitCatalog.identify(try file())).circuit
        let due = EdgeMeasurementPlan.Due(key: circuit.id, circuit: circuit, sessions: sessions, picture: "a.jpg")
        func reading() -> EdgeMeasurement.Reading {
            EdgeMeasurement.Laps.read(sessions) { LogbookReferences.load($0, through: mappings, tracks: tracks) }
        }
        #expect(due.note(of: .unclear, from: reading()) != nil)
        try change(.moved)
        let without = reading()
        #expect(without.isWhole && !without.hasAllLaps)
        #expect(due.note(of: .noLap, from: without) == nil)
    }

    /// What is noted as tried is what the file was read with: not a line saved since, which may time the laps
    /// and would then never be tried.
    @MainActor @Test func figuresNotReadSayWithWhichLinesTheyWereLookedFor() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try await added()
        #expect(!LogbookReferences.figuresAreDue(of: entry, in: tracks))
        entry.gripMeasurement = 0
        try logbook.save(entry)
        try change(.removed)
        let (logbook, mappings, tracks) = (logbook, mappings, tracks)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks })
        let once = LogbookMappingReadingTests.Once()
        let written = await writer.write(entry.id, keepingModified: false) { entry, mappings, tracks in
            // While it is read: read again, and the lines are those of the second reading.
            once { try? change(.moved) }
            return LogbookReferences.readFiguresAgain(of: &entry, through: mappings, tracks: tracks)
        }
        let left = try #require(written.entry)
        #expect(once.runs == 2 && LogbookReferences.figuresAreDue(of: left, in: tracks))
        let moved = LogbookReferences.lapLines(for: left, in: tracks)
        #expect(written.lines == moved && moved.own != nil)
        // And before the caller has looked.
        try change(.kept)
        var tried = LapLinesTried()
        tried.note(written.lines, for: left.id)
        let now = LogbookReferences.lapLines(for: [left], in: tracks)
        #expect(tried.takeChanged(now: now) == [left.id])
    }

    @Test func whyThereAreNoLapsIsSaid() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        try change(.moved)
        let read = LogbookReferences.load(entry, through: mappings, tracks: tracks)
        #expect(LapsUnavailable(entry, readAs: read) == .notTimed)
        #expect(LapsUnavailable(entry, readAs: nil) == .fileNotRead)
        #expect(!LapsUnavailable.notTimed.words.contains("moved"), "its file is where it was")
    }
}
