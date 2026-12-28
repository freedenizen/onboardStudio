import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #931 through the files: a session of the Logbook is read through its own mapping, its car's and the
/// one for all sessions, and the figures kept on it are read again when another is in force. The
/// fixture's speed column is miles an hour; the mappings here say otherwise, as nobody's would.
@Suite("The Logbook reads a session through its attribute mapping (#931)", .serialized)
struct LogbookMappingReadingTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "mapped-\(UUID().uuidString)")
    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }

    static let speed = ChannelRole.speed.identifier
    /// The speed read as metres a second, and as kilometres an hour.
    static let metres = AttributeMappingTable([speed: AttributeMapping(sourceUnit: "m/s")])
    static let kilometres = AttributeMappingTable([speed: AttributeMapping(sourceUnit: "km/h")])
    static let mph = 0.44704

    func copy(_ name: String = "session.csv", of fixture: URL = CornerExportsTests.fixture) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try FileManager.default.copyItem(at: fixture, to: url)
        // Its own bytes, so each copy is a session.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("# \(name)\n".utf8))
        try handle.close()
        return url
    }

    /// A session as the build before wrote it: read as the file is, no word of a mapping.
    func entered(_ name: String = "session.csv", car: String = "") throws -> LogbookEntry {
        let url = try copy(name)
        let session = try FormatDetector.importSession(at: url)
        let entry = try LogbookEntry.make(
            session: session, file: url, importerID: "racerender-csv", circuitID: nil, car: car)
        #expect(entry.figuresMappingKey == nil)
        try logbook.save(entry)
        return try #require(logbook.entry(id: entry.id))
    }

    /// The app's own reader over the sessions that are due; returns those whose figures are now from the
    /// mapping in force.
    @MainActor func readDue(_ mappings: LogbookMappings, tracks: TrackLibrary? = nil) async -> Set<UUID> {
        let logbook = logbook
        var read: Set<UUID> = []
        let reader = LogbookMappingReader(
            writer: LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks }),
            kept: { entry in
                if entry.figuresMappingKey ?? "" == mappings.reading(for: entry).figuresKey { read.insert(entry.id) }
            })
        reader.read(logbook.entries(), through: mappings, tracks: tracks)
        await reader.finished()
        return read
    }

    func ratio(_ a: Double?, _ b: Double?) throws -> Double { try #require(a) / #require(b) }

    // MARK: - Reading

    @Test func aSessionIsReadThroughTheChainAndAsTheFileIsWhenAskedTo() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try entered(car: "Red")
        func top(_ session: TelemetrySession?) -> Double? { session?[.speed]?.maxValue }
        let plain = LogbookReferences.load(entry, as: .asInTheFile, tracks: nil)
        #expect(plain?.mappingKey.isEmpty == true)
        let all = LogbookMappings(allSessions: Self.kilometres)
        let byAll = LogbookReferences.load(entry, through: all, tracks: nil)
        #expect(try abs(ratio(top(byAll), top(plain)) - 1 / 3.6 / Self.mph) < 1e-6)
        #expect(byAll?.mappingKey == Self.kilometres.readingKey)
        let car = LogbookMappings(
            allSessions: Self.kilometres, cars: [Car(name: "red", attributeMappings: Self.metres)])
        #expect(
            try abs(ratio(top(LogbookReferences.load(entry, through: car, tracks: nil)), top(plain)) - 1 / Self.mph)
                < 1e-6)
        entry.ownMapping = Self.kilometres
        #expect(try abs(ratio(top(LogbookReferences.load(entry, through: car, tracks: nil)), top(byAll)) - 1) < 1e-9)
        // The settings hold the mapping, so reading by them alone does not leave it out.
        let settings = entry.readingSettings(
            SessionReading(mapping: car.inForce(for: entry), processing: DataProcessing()))
        let bySettings = try ProjectCompiler.importData(at: #require(entry.resolveFile()), settings: settings)
        #expect(bySettings.mappingKey == Self.kilometres.readingKey && top(bySettings) == top(byAll))
    }

    // MARK: - The update

    @Test func aLogbookFromTheBuildBeforeIsReadOnceForTheMappingInSettings() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = try [entered("a.csv", car: "Red"), entered("b.csv")]
        let settings = LogbookMappings(allSessions: Self.metres)
        #expect(try await readDue(settings) == Set(old.map(\.id)))
        for before in old {
            let after = try #require(logbook.entry(id: before.id))
            #expect(try abs(ratio(after.topSpeed, before.topSpeed) - 1 / Self.mph) < 1e-6)
            #expect(after.laps.map(\.seconds) == before.laps.map(\.seconds))
            #expect(after.laps.map(\.number) == before.laps.map(\.number))
            #expect(after.bestLap == before.bestLap && after.bestLapNumber == before.bestLapNumber)
            #expect(after.laps.first { $0.isComplete }?.topSpeed != before.laps.first { $0.isComplete }?.topSpeed)
            #expect(after.corners.map(\.minimumSpeed) != before.corners.map(\.minimumSpeed))
            #expect(after.modified == before.modified, "nobody edited it")
            // As it comes to when it is added now, with that mapping.
            let fresh = try LogbookEntry.make(
                session: #require(LogbookReferences.load(before, through: settings, tracks: nil)),
                file: #require(before.resolveFile()), importerID: "racerender-csv", circuitID: nil)
            #expect(after.topSpeed == fresh.topSpeed && after.laps == fresh.laps && after.corners == fresh.corners)
            #expect(after.optimalLap == fresh.optimalLap && after.grip == fresh.grip && after.gps == fresh.gps)
        }
        // And not again, at the next launch or any other.
        #expect(settings.due(in: logbook.entries()).isEmpty)
    }

    @Test func withNoMappingNothingIsReadAndNoFileIsWritten() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        let file = logbook.url(for: entry.id)
        let bytes = try Data(contentsOf: file)
        #expect(try await readDue(logbook.mappings(allSessions: .init())).isEmpty)
        #expect(await readFiguresAgain(of: [entry.id], in: logbook).isEmpty)
        #expect(try Data(contentsOf: file) == bytes)
        // Nor for one that only says what to show it in.
        let shown = LogbookMappings(allSessions: .init([Self.speed: AttributeMapping(displayUnit: "km/h")]))
        #expect(try await readDue(shown).isEmpty)
        #expect(try Data(contentsOf: file) == bytes)
    }

    @Test func aCarsChangeReadsItsSessionsAndNotOneThatSaysItItself() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let plain = try entered("a.csv", car: "Red")
        let own = try entered("b.csv", car: "Red")
        let other = try entered("c.csv", car: "Blue")
        try logbook.changeMappings([.init(at: .session(own.id), rows: Self.kilometres.rows)])
        #expect(try await readDue(logbook.mappings(allSessions: .init())) == [own.id])
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        #expect(try await readDue(logbook.mappings(allSessions: .init())) == [plain.id])
        #expect(logbook.entry(id: other.id) == other)
        // Cleared, the figures are the file's again.
        try logbook.changeMappings([.init(at: .car("Red"), from: Self.metres, to: .init())])
        #expect(try await readDue(logbook.mappings(allSessions: .init())) == [plain.id])
        // But for the note of what timed its laps, which the reading found out (#934).
        var noted = plain
        noted.lapTiming = .file(sectors: SectorSpec())
        #expect(logbook.entry(id: plain.id) == noted)
    }

    // MARK: - Files that cannot be read

    @Test func aFileThatIsGoneKeepsItsFiguresAndIsReadWhenItIsBack() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered()
        let url = try #require(entry.resolveFile())
        let aside = directory.appending(path: "aside")
        // Copied and removed, not moved: a bookmark follows a move.
        try FileManager.default.copyItem(at: url, to: aside)
        try FileManager.default.removeItem(at: url)
        let mappings = LogbookMappings(allSessions: Self.metres)
        var tried = entry
        #expect(LogbookReferences.readFigures(of: &tried, through: mappings) == .missing)
        #expect(tried == entry)
        try FileManager.default.copyItem(at: aside, to: url)
        #expect(try await readDue(mappings) == [entry.id])
    }

    @Test func aFileThatCannotBeReadSaysSoAndIsNotTriedAgain() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered()
        try Data([0, 1, 2]).write(to: #require(entry.resolveFile()))
        let mappings = LogbookMappings(allSessions: Self.metres)
        #expect(try await readDue(mappings).isEmpty)
        let kept = try #require(logbook.entry(id: entry.id))
        #expect(kept.topSpeed == entry.topSpeed && kept.laps == entry.laps)
        #expect(kept.couldNotBeRead(withMapping: Self.metres.readingKey))
        #expect(mappings.due(in: logbook.entries()).isEmpty, "not at every launch")
        #expect(LogbookMappings(allSessions: Self.kilometres).due(in: logbook.entries()).count == 1)
    }
}

extension LogbookMappingReadingTests {
    // MARK: - Laps the file does not count

    func lapless() throws -> URL { try Self.lapless(in: directory) }

    /// The fixture at a circuit, without the laps its logger counted, written in `directory`.
    static func lapless(in directory: URL) throws -> URL {
        let text = try String(contentsOf: ConfigurationImportTests.csv, encoding: .utf8)
        var lap: Int?
        let lines = text.components(separatedBy: .newlines).filter { !$0.hasPrefix("# Lap") }.map { line in
            var cells = line.components(separatedBy: ",")
            if line.hasPrefix("Time,") { lap = cells.firstIndex(of: "Lap") }
            if let lap, cells.count > lap { cells.remove(at: lap) }
            return cells.joined(separator: ",")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "phone.csv")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func aSessionTimedByItsCircuitsLineKeepsItsLapsAndTheirFigures() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try lapless()
        let file = try FormatDetector.importSession(at: url)
        try #require(file.laps.isEmpty)
        let circuit = try #require(CircuitCatalog.identify(file)).circuit
        let (latitude, longitude) = try (#require(file[.latitude]), #require(file[.longitude]))
        let tracks = TrackLibrary(directory: directory.appending(path: "tracks"))
        func setLine(at index: Int) throws {
            try tracks.save(
                TrackDefinition(
                    circuitID: circuit.id, name: circuit.name, latitude: circuit.latitude,
                    longitude: circuit.longitude,
                    startFinish: LapLineSpec(latitude: latitude.values[index], longitude: longitude.values[index])))
        }
        try setLine(at: 20)
        _ = await TrackDayImport.run([url], into: logbook, tracks: tracks)
        // As an earlier build keeps it, not knowing of what timed it (#934).
        func forgetTiming() throws -> LogbookEntry {
            var entry = try #require(logbook.entries().first)
            entry.lapTiming = nil
            try logbook.save(entry)
            return try #require(logbook.entry(id: entry.id))
        }
        let entry = try forgetTiming()
        try #require(entry.completeLapCount > 1 && !entry.corners.isEmpty)
        let mappings = LogbookMappings(allSessions: Self.metres)
        #expect(try await readDue(mappings, tracks: tracks) == [entry.id])
        #expect(logbook.entry(id: entry.id)?.lapTiming?.source == .circuit, "found out by the reading")
        let read = try forgetTiming()
        #expect(read.laps.map(\.seconds) == entry.laps.map(\.seconds))
        let best = try #require(entry.laps.firstIndex { $0.number == entry.bestLapNumber })
        #expect(try abs(ratio(read.laps[best].topSpeed, entry.laps[best].topSpeed) - 1 / Self.mph) < 1e-6)
        #expect(!read.corners.isEmpty && read.corners.map(\.minimumSpeed) != entry.corners.map(\.minimumSpeed))
        // The line moved since: the laps' own figures stay, and only the whole session's are read.
        try setLine(at: 60)
        let moved = LogbookMappings(allSessions: Self.kilometres)
        #expect(try await readDue(moved, tracks: tracks) == [entry.id])
        let left = try #require(logbook.entry(id: entry.id))
        #expect(left.laps == read.laps && left.corners == read.corners && left.grip == read.grip)
        #expect(left.topSpeed != read.topSpeed && moved.due(in: logbook.entries()).isEmpty)
        // Which the session says, and with which line its laps were looked for: not again for that one.
        #expect(left.lapFiguresBehind?.mappingKey == Self.metres.readingKey)
        #expect(LogbookReferences.dueForMapping(in: [left], through: moved, tracks: tracks).isEmpty)
        // The line put back, they are read too, and nothing is behind any more.
        try setLine(at: 20)
        #expect(Array(LogbookReferences.dueForMapping(in: [left], through: moved, tracks: tracks).keys) == [entry.id])
        #expect(await readDue(moved, tracks: tracks) == [entry.id])
        let whole = try #require(logbook.entry(id: entry.id))
        #expect(whole.lapFiguresBehind == nil && whole.topSpeed == left.topSpeed)
        #expect(whole.laps.map(\.seconds) == entry.laps.map(\.seconds))
        #expect(try abs(ratio(whole.laps[best].topSpeed, entry.laps[best].topSpeed) - 1 / 3.6 / Self.mph) < 1e-6)
        #expect(LogbookReferences.dueForMapping(in: [whole], through: moved, tracks: tracks).isEmpty)
        _ = try forgetTiming()
        // Left behind again, and back to the mapping they are from: they are right as they are.
        try setLine(at: 60)
        _ = await readDue(mappings, tracks: tracks)
        #expect(logbook.entry(id: entry.id)?.lapFiguresBehind?.mappingKey == Self.kilometres.readingKey)
        _ = await readDue(moved, tracks: tracks)
        #expect(logbook.entry(id: entry.id)?.lapFiguresBehind == nil)
        #expect(logbook.entry(id: entry.id)?.laps == whole.laps)
    }

    // MARK: - Into the Logbook

    @Test func aFileAddedForACarWithAMappingIsEnteredWithItsFigures() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try copy()
        try logbook.saveCars([Car(name: "Red", attributeMappings: Self.metres)])
        let file = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv", circuitID: nil)
        _ = await TrackDayImport.run([url], into: logbook, car: "Red")
        let entry = try #require(logbook.entries().first)
        #expect(try abs(ratio(entry.topSpeed, file.topSpeed) - 1 / Self.mph) < 1e-6)
        #expect(logbook.mappings(allSessions: .init()).due(in: logbook.entries()).isEmpty)
    }

    /// Entering it does not read the file a second time, which would hold the video's window up: the
    /// session says what it was read with, and is due.
    @Test func aSessionEnteredFromAVideoIsLeftDueForTheLogbooksChain() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try copy()
        var settings = DataInputSettings(attributeMappings: Self.metres)
        settings.importerID = "racerender-csv"
        let session = try ProjectCompiler.importData(at: url, settings: settings)
        let enrolment = try ProjectLogbook.enter(.init(url: url, session: session, car: "Red"), into: logbook)
        #expect(enrolment.entry.figuresMappingKey == Self.metres.readingKey)
        #expect(enrolment.entry.topSpeed == SessionStats.topSpeed(of: session, leavingOut: session.unsoundStretches))
        #expect(LogbookMappings().due(in: logbook.entries()) == [enrolment.entry.id: ""])
        #expect(await readDue(LogbookMappings()) == [enrolment.entry.id])
        let plain = try FormatDetector.importSession(at: url)
        let read = try #require(logbook.entry(id: enrolment.entry.id))
        #expect(read.topSpeed == SessionStats.topSpeed(of: plain, leavingOut: plain.unsoundStretches))
        #expect(read.figuresMappingKey == nil && LogbookMappings().due(in: [read]).isEmpty)
    }

    /// A drive without laps, which the Logbook has from another file read through a mapping that makes it
    /// further: a video that adds it is given that one, with no file read again.
    @Test func aDriveWithoutLapsAddedToAVideoIsTheOneTheLogbookHas() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = CornerExportsTests.fixture.deletingLastPathComponent().appending(path: "track.gpx")
        let session = try FormatDetector.importSession(at: url)
        try #require(session.laps.isEmpty && session.duration > 0 && session.info.createdAt != nil)
        var kept = try LogbookEntry.make(
            session: session, file: url, importerID: "gpx", circuitID: nil, hashed: ("another export", 1))
        kept.distanceMeters = try #require(kept.distanceMeters) / Self.mph
        kept.figuresMappingKey = Self.metres.readingKey
        try logbook.save(kept)
        let same = try ProjectLogbook.enter(.init(url: url, session: session), into: logbook)
        #expect(!same.isNew && same.entry.id == kept.id && logbook.entries().count == 1)
        // The next drive of the day, as long to the second, is entered.
        var next = session
        next.info.createdAt = session.info.createdAt?.addingTimeInterval(session.duration + 300)
        let another = try ProjectLogbook.enter(.init(url: url, session: next), into: logbook)
        #expect(another.isNew && logbook.entries().count == 2)
    }

    // MARK: - Videos

    /// What a video takes from the Logbook's sessions.
    struct Drawn {
        let best: LapProfile
        let reference: LapProfile
        let details: [String: String]
    }

    /// A video with an attribute mapping of its own draws a Logbook session as it did, whatever is set for
    /// the session or its car. One that follows the Logbook's (#933) is in `VideoMappingReadingTests`.
    @Test func aVideoDrawsALogbookSessionAsItDid() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var best = try entered("best.csv", car: "Red")
        best.trackName = "Stadium"
        try logbook.save(best)
        let own = try copy("own.csv")
        var visit = try LogbookEntry.make(
            session: FormatDetector.importSession(at: own), file: own, importerID: "racerender-csv", circuitID: nil,
            car: "Red")
        visit.trackName = "Stadium"
        visit.bestLap = visit.bestLap.map { $0 + 1 }
        try logbook.save(visit)
        var settings = DataInputSettings()
        settings.logbookEntryID = visit.id
        let data = Input(label: "d", source: MediaReference(path: own.path), kind: .data(settings))
        let timer = DisplayObject(
            label: "D", inputID: data.id, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        let text = DisplayObject(label: "T", inputID: nil, frame: .full, kind: .text(TextParams(text: "{pb}")))
        var project = Project(inputs: [data], displayObjects: [timer, text])
        project.details.car = "Red"
        project.coaching = CoachingSettings(dataInputID: data.id, reference: .logbook(entryID: best.id, lap: nil))
        let location = ProjectLocation(directory.appending(path: "x.onboardproj"))
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook.directory) {
            func drawn() async throws -> Drawn {
                let loaded = try await ProjectCompiler.load(
                    project, location: location, globalAttributeMappings: AttributeMappingTable())
                let track = CoachingTracks.make(for: project, sessions: loaded.sessions, previous: nil)[data.id]
                #expect(track?.referencePhrase.hasPrefix("Stadium") == true, "read against the Logbook's session")
                let best = try #require(loaded.personalBests[data.id])
                let reference = try #require(track?.reference)
                return Drawn(best: best, reference: reference, details: loaded.derivedDetails)
            }
            let before = try await drawn()
            try logbook.changeMappings([
                .init(at: .car("Red"), rows: Self.metres.rows),
                .init(at: .session(best.id), rows: Self.kilometres.rows),
            ])
            #expect(try await readDue(logbook.mappings(allSessions: .init())).count == 2)
            let after = try await drawn()
            #expect(after.best.elapsed == before.best.elapsed)
            #expect(after.best.channels[.speed] == before.best.channels[.speed])
            #expect(after.reference.elapsed == before.reference.elapsed)
            #expect(after.reference.channels[.speed] == before.reference.channels[.speed])
            #expect(after.details == before.details && after.details["pb"] != nil)
        }
    }
}
