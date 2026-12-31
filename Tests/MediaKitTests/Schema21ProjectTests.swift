import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// `Tests/Fixtures/schema-21.onboardproj`, written by the build before a video could follow the Logbook's laps
/// (#934): a file timed, split and named in the video, one by its own laps, both entered in a Logbook, read
/// against a lap of another session. It is timed, split and drawn as that build did, whatever the
/// Logbook times those sessions by.
@Suite("A project saved at schema 21, compiled (#934)", .serialized)
struct Schema21ProjectTests {
    static let location = ProjectLocation(
        TrackDayImportTests.fixtures.appending(path: "schema-21.onboardproj"))
    let files = FileTimingTests()

    static func before() throws -> Project {
        let project = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: location.jsonURL))
        try #require(project.schemaVersion == 21)
        return project
    }

    /// `saved` with what opening it pins of a reading changed since: a lap timed across each stop of a
    /// RaceChrono CSV (#1004), and whose the traffic marks are (#937). No file here has a stop, nor a mark, so that is
    /// all that differs.
    static func pinned(_ saved: Project) -> Project {
        var project = saved
        for index in project.inputs.indices {
            project.inputs[index].changeDataSettings { ($0.legacyLapsAcrossStops, $0.legacyOwnTraffic) = (true, true) }
        }
        return project
    }

    /// With the Logbook and the circuits of this test, and never the user's.
    func load(_ project: Project) async throws -> ProjectCompiler.LoadedProject {
        let (directory, tracks) = (files.logbook.directory, files.tracks)
        return try await ProjectCompiler.$scopedLogbookDirectory.withValue(directory) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(tracks) {
                let loaded = try await ProjectCompiler.load(
                    project, location: Self.location, globalAttributeMappings: AttributeMappingTable())
                #expect(loaded.problems.isEmpty)
                return loaded
            }
        }
    }

    static func expectTheSame(
        _ now: ProjectCompiler.LoadedProject, as before: ProjectCompiler.LoadedProject
    ) async throws {
        #expect(now.sessions.count == 2 && before.sessions.count == 2)
        for (id, old) in before.sessions {
            let new = try #require(now.sessions[id])
            #expect(new.laps == old.laps && new.sectors == old.sectors && new.turnNames == old.turnNames)
            #expect(new.channels == old.channels)
        }
        for id in before.sessions.keys {
            #expect(now.personalBests[id]?.elapsed == before.personalBests[id]?.elapsed)
            #expect(now.coaching[id]?.reference.elapsed == before.coaching[id]?.reference.elapsed)
            #expect(now.coaching[id]?.referencePhrase == before.coaching[id]?.referencePhrase)
        }
        try await Schema18ProjectTests.expectTheSameFrames(now, as: before)
    }

    /// The sessions of the video, and the one it is read against, which is the best at the circuit.
    func fillLogbook() throws -> [LogbookEntry] {
        let project = try Self.before()
        guard case .logbook(let other, _) = project.coaching?.reference else {
            throw CocoaError(.coderReadCorrupt)
        }
        let ids = project.dataInputs.compactMap { $0.dataSettings?.logbookEntryID } + [other]
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        return try ids.enumerated().map { index, id in
            // Its own bytes, so that each is a session.
            let url = files.directory.appending(path: "\(index).csv")
            try (Data(contentsOf: FileTimingTests.counted) + Data("# \(index)\n".utf8)).write(to: url)
            let session = try FormatDetector.importSession(at: url)
            var entry = try LogbookEntry.make(
                session: session, file: url, importerID: "racerender-csv",
                circuitID: CircuitCatalog.identify(session)?.circuit.id, car: "Red")
            entry.id = id
            entry.lapTiming = .file(sectors: SectorSpec())
            if index < 2 { entry.bestLap = entry.bestLap.map { $0 + 5 } }
            try files.logbook.save(entry)
            return try #require(files.logbook.entry(id: id))
        }
    }

    /// Against the numbers in the file: the first is timed by the line set in it, which the car first crosses
    /// some way into the drive, and the second by the laps its logger counted.
    @Test func eachFileHasItsOwnLaps() async throws {
        defer { files.forget() }
        let loaded = try await load(try Self.location.load())
        let sessions = loaded.project.dataInputs.compactMap { loaded.sessions[$0.id] }
        #expect(sessions.map { $0.laps.map(\.number) } == [[0, 1, 2, 3, 4], [1, 2, 3, 4]])
        #expect(sessions.map { $0.sectors?.count } == [3, 4])
        #expect(sessions[0].turnNames.map(\.label) == ["V1", "V2"])
    }

    /// The numbers were printed by the build at schema 21 (main at 454792b4) for this project and `fillLogbook`:
    /// the lap each file is read against, and its laps, to the hundredth. The fixture's data is invented.
    @Test func itIsReadAgainstTheLapsThatBuildReadItAgainst() async throws {
        defer { files.forget() }
        _ = try fillLogbook()
        let loaded = try await load(try Self.location.load())
        let ids = loaded.project.dataInputs.map(\.id)
        try #require(ids.count == 2)
        func near(_ window: LapProfile.Window?, _ start: Double, _ end: Double) -> Bool {
            window.map { abs($0.start - start) < 0.01 && abs($0.end - end) < 0.01 } ?? false
        }
        let starts = ids.map { loaded.sessions[$0]?.laps.map { ($0.start * 100).rounded() / 100 } }
        #expect(starts == [[0, 12, 53.14, 95.1, 138.89], [0, 41.2, 85.8, 127]])
        // The lap of the third session, by its number in the file, and its best.
        let coached = ids.map { loaded.coaching[$0] }
        #expect(coached.map { $0?.referencePhrase } == ["Thunderhill Raceway Park, lap 2", "your session best"])
        #expect(near(coached[0]?.reference.window, 41.2, 82.4) && near(coached[1]?.reference.window, 127, 168.2))
        #expect(abs((coached[0]?.reference.elapsed.last ?? 0) - 41.2) < 0.01)
        #expect(near(loaded.personalBests[ids[0]]?.window, 127, 168.2) && loaded.personalBests[ids[1]] == nil)
        #expect(abs((loaded.personalBests[ids[0]]?.elapsed.last ?? 0) - 41.2) < 0.01)
    }

    @Test func itIsTimedAndDrawnAsItWas() async throws {
        defer { files.forget() }
        _ = try fillLogbook()
        let now = try Self.location.load()
        #expect(now.schemaVersion == Project.currentSchemaVersion)
        #expect(try !ProjectCompiler.needsRecompile(from: Self.pinned(Self.before()), to: now))
        let (old, new) = (try await load(try Self.before()), try await load(now))
        #expect(old.personalBests.count == 1 && old.coaching.count == 2)
        try await Self.expectTheSame(new, as: old)
    }

    /// The sessions it was entered as are timed by a line and split by gates after it was saved, their circuit's
    /// turns named, and the one it is read against is timed by the line too.
    @Test func aLineInTheLogbookNeverReachesIt() async throws {
        defer { files.forget() }
        let entries = try fillLogbook()
        let old = try await load(try Self.before())
        let line = try FileTimingTests.line(at: 90)
        let sectors = SectorSpec(mode: .manual, lines: [try FileTimingTests.line(at: 160)])
        try files.save(line: line, turns: try FileTimingTests.turns(), sectors: sectors)
        for var entry in entries {
            let outcome = LogbookReferences.retime(
                &entry, by: .circuit(line, sectors: sectors), through: LogbookMappings(), tracks: files.tracks)
            try #require(outcome == .read)
            try files.logbook.save(entry)
        }
        // Opened from the file, asked to follow as every open video is, edited and saved.
        var project = try Self.location.load()
        let refreshed = project.followLaps { id in
            files.logbook.entry(id: id).flatMap {
                SessionLapSetup(of: $0, definition: LogbookReferences.definition(for: $0, in: files.tracks))
            }
        }
        #expect(refreshed.isEmpty)
        project.details.event = "Again"
        project = try Project.decode(project.encoded())
        try await Self.expectTheSame(try await load(project), as: old)
        // The same file told to follow is timed otherwise, so the above is no accident.
        for index in project.inputs.indices {
            project.inputs[index].changeDataSettings { $0.followsLogbookLaps = true }
        }
        let taken = project.followLaps { id in
            files.logbook.entry(id: id).flatMap { SessionLapSetup(of: $0, definition: nil) }
        }
        #expect(taken.count == 2)
        let following = try await load(project)
        for (id, before) in old.sessions { #expect(following.sessions[id]?.laps != before.laps) }
    }

    /// A new video given the same files, setup and overlays, and following nothing.
    @Test func aNewProjectWithTheSameFilesIsTheSame() async throws {
        defer { files.forget() }
        _ = try fillLogbook()
        let before = try Self.before()
        var fresh = Project()
        fresh.inputs = before.inputs
        fresh.displayObjects = before.displayObjects
        fresh.coaching = before.coaching
        try await Self.expectTheSame(try await load(fresh), as: try await load(before))
    }
}
