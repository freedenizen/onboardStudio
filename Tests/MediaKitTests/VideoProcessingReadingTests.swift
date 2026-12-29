import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #935 for a video, through the files: one that follows its session reads the file as the Logbook does, from the
/// copy it keeps, and one with settings of its own works on the positions with the rest.
@Suite("A video reads its session's data as the Logbook does (#935)", .serialized)
struct VideoProcessingReadingTests {
    let drives = LogbookMappingReadingTests()
    var location: ProjectLocation { ProjectLocation(drives.directory.appending(path: "x.onboardproj")) }

    func forget() { try? FileManager.default.removeItem(at: drives.directory) }

    static let car = DataProcessing(
        resampleHertz: 4, smoothingSeconds: 3, calculatedFields: [LogbookMappingReadingTests.kph])

    static func mappings(_ car: DataProcessing) -> LogbookMappings {
        LogbookMappings(allSessions: .init(), processing: .init(), cars: [Car(name: "Red", processing: car)])
    }

    /// A video of the session as the app makes one, with the laps and the processing in force.
    func video(of entry: LogbookEntry, _ mappings: LogbookMappings) throws -> Project {
        var settings = DataInputSettings()
        settings.importerID = "racerender-csv"
        settings.logbookEntryID = entry.id
        settings.logbookMapping = mappings.inForce(for: entry)
        settings.followsLogbookLaps = true
        settings.takeLaps(try #require(SessionLapSetup(of: entry, definition: nil)))
        settings.followProcessing(mappings.processing(for: entry))
        return Project(inputs: [
            Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        ])
    }

    /// `logbook`: the one at hand, which is none on another Mac.
    func load(
        _ project: Project, logbook: URL? = nil, reusing previous: ProjectCompiler.LoadedProject? = nil
    ) async throws -> ProjectCompiler.LoadedProject {
        let none = drives.directory.appending(path: "None")
        return try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook ?? none) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(
                TrackLibrary(directory: drives.directory.appending(path: "Tracks"))
            ) {
                let loaded = try await ProjectCompiler.load(
                    project, location: location, reusing: previous, globalAttributeMappings: .init())
                #expect(loaded.problems.isEmpty)
                return loaded
            }
        }
    }

    func session(_ project: Project) async throws -> TelemetrySession {
        try #require(try await load(project).sessions[project.inputs[0].id])
    }

    /// Smoothed for the car, and switched off for the session: the video has the Logbook's laps and its channels.
    /// There is no Logbook at hand as it is read, which is how `onboard render` reads one on another Mac.
    @Test(arguments: [false, true]) func itIsTheLogbooksReading(off: Bool) async throws {
        defer { forget() }
        var entry = try drives.timedInAHairpin()
        if off { entry.processing = DataProcessing(resampleHertz: 0, smoothingSeconds: 0) }
        let mappings = Self.mappings(Self.car)
        let project = try video(of: entry, mappings)
        let logbooks = try #require(LogbookReferences.load(entry, through: mappings, tracks: nil))
        let read = try await session(project)
        #expect(read.laps == logbooks.laps && read.sectors == logbooks.sectors)
        #expect(read.channels == logbooks.channels && read[.aux("kph")] != nil)
        #expect(read.laps.filter(\.isComplete).count == 6)
        // Saved and opened again, it is what it was.
        #expect(try await session(try Project.decode(try project.encoded())).channels == read.channels)

        // Its own, with the same settings: the positions are averaged too, and the narrow line is missed.
        var own = project
        own.useOwnProcessing(project.inputs[0].id)
        let owns = try await session(own)
        #expect((owns.channels == read.channels) == off && (owns.laps == read.laps) == off)
    }

    /// With nothing set at any level a video made now reads what one of schema 22 with untouched settings does.
    @Test func withNothingSetItIsReadAsBefore() async throws {
        defer { forget() }
        let entry = try drives.timedInAHairpin()
        let project = try video(of: entry, LogbookMappings())
        var before = project
        before.inputs[0].changeDataSettings { $0.followsLogbookProcessing = false }
        #expect(before.inputs[0].dataSettings?.processing == DataInputSettings().processing)
        let loaded = try await load(before)
        #expect(ProjectCompiler.isUnchanged(project.inputs[0], in: project, since: loaded, global: .init()))
        let old = try #require(loaded.sessions[before.inputs[0].id])
        let new = try await session(project)
        #expect(new.channels == old.channels && new.laps == old.laps && new.sectors == old.sectors)
        #expect(new.readingKey == old.readingKey && new.gpsQuality == old.gpsQuality)
    }

    /// Nothing is smoothed, and whose settings they are still decides what the file is read into: a file without a
    /// speed, and none wanted from its positions, has two runs with a stop between them as two or as one; and a calculated
    /// field with the name of what a receiver says is taken for it or is not (review of #1042).
    @Test(arguments: [true, false]) func changingOverReadsWhatAFreshCompileReads(runs: Bool) async throws {
        defer { forget() }
        let following = runs ? try videoOfAStop() : try videoRatedByAField()
        let id = following.inputs[0].id
        try #require(following.inputs[0].dataSettings?.worksOnSamples == false)
        var own = following
        own.useOwnProcessing(id)
        let fresh = (following: try await session(following), own: try await session(own))
        if runs {
            #expect([fresh.following, fresh.own].map { $0.laps.listed.filter(\.isComplete).count } == [2, 1])
        } else {
            #expect([fresh.following, fresh.own].map { $0.gpsQuality?.satellites } == [nil, 3])
        }
        #expect(fresh.following.mappingKey != fresh.own.mappingKey, "the Logbook would take one for the other")
        var loaded = try await load(following)
        for (project, expected) in [(own, fresh.own), (following, fresh.following), (own, fresh.own)] {
            loaded = try await load(project, reusing: loaded)
            let read = try #require(loaded.sessions[id])
            #expect(read.laps == expected.laps && read.gpsQuality == expected.gpsQuality)
            #expect(read.channels == expected.channels && read.readingKey == expected.readingKey)
        }
    }

    /// Two pulls up one straight of an invented drive, timed in runs, with a stop before each. Nothing in
    /// the file says how fast.
    private func videoOfAStop() throws -> Project {
        func coordinate(_ metres: Double) -> Double { -122 + metres / (111_320 * cos(45 * Double.pi / 180)) }
        func line(_ metres: Double) -> LapLineSpec {
            LapLineSpec(latitude: 45, longitude: coordinate(metres), headingDegrees: 90, halfWidthMeters: 10)
        }
        let pull = (0...150).map { Double($0) * 2 }
        let stand = [Double](repeating: 0, count: 60)
        let metres = stand + pull + stand + pull
        let rows = metres.enumerated().map { String(format: "%.1f,45,%.8f", Double($0) / 10, coordinate($1)) }
        try FileManager.default.createDirectory(at: drives.directory, withIntermediateDirectories: true)
        let url = drives.directory.appending(path: "stop.csv")
        try (["# RaceRender Data", "Time,Latitude,Longitude"] + rows).joined(separator: "\n")
            .write(to: url, atomically: true, encoding: .utf8)
        var settings = DataInputSettings()
        settings.importerID = "racerender-csv"
        settings.logbookEntryID = UUID()
        (settings.lapLine, settings.runFinishLine) = (line(20), line(250))
        settings.followProcessing(DataProcessing(deriveSpeedFromPosition: false))
        return Project(inputs: [Input(label: "d", source: MediaReference(path: url.path), kind: .data(settings))])
    }

    private func videoRatedByAField() throws -> Project {
        let field = CalculatedFieldSpec(name: "satellites", expression: "speed * 0 + 3")
        let car = DataProcessing(calculatedFields: [field])
        return try video(of: try drives.timedInAHairpin(), Self.mappings(car))
    }

    /// Over and back by Undo, which puts the project of before back, with a compile that has the last one's sessions
    /// at hand as the editor's has.
    @Test func changingOverAndBackIsReadAgain() async throws {
        defer { forget() }
        let following = try video(of: try drives.timedInAHairpin(), Self.mappings(Self.car))
        let id = following.inputs[0].id
        var own = following
        own.useOwnProcessing(id)
        #expect(ProjectCompiler.needsRecompile(from: following, to: own))
        let first = try await load(following)
        let second = try await load(own, reusing: first)
        #expect(second.sessions[id]?[.latitude] != first.sessions[id]?[.latitude])
        let back = try await load(following, reusing: second)
        #expect(back.sessions[id]?.channels == first.sessions[id]?.channels)
        #expect(back.sessions[id]?.laps == first.sessions[id]?.laps)
    }

    /// Changed for the car while the video is open: the copy is replaced and the file is read again.
    @Test func aChangeInTheLogbookIsTakenThenRead() async throws {
        defer { forget() }
        let entry = try drives.timedInAHairpin()
        var project = try video(of: entry, LogbookMappings())
        let id = project.inputs[0].id
        let before = try await load(project)
        let changes = project.followProcessing { $0 == entry.id ? Self.mappings(Self.car).processing(for: entry) : nil }
        #expect(changes.map(\.input) == [id])
        let after = try await load(project, reusing: before)
        #expect(try #require(after.sessions[id]?[.speed]?.maxValue) < #require(before.sessions[id]?[.speed]?.maxValue))
        #expect(after.sessions[id]?.laps == before.sessions[id]?.laps, "no lap time moved")
    }

    /// A lap of another session set against it is worked on as that session is, and read again when that changes; for
    /// a video with settings of its own it is read as its file has it, as every video drew it.
    @Test func anotherSessionsLapIsWorkedOnAsItIsThere() async throws {
        defer { forget() }
        let videos = VideoMappingReadingTests()
        defer { try? FileManager.default.removeItem(at: videos.directory) }
        let (best, visit) = (
            try videos.session("best.csv", car: "Blue"), try videos.session("own.csv", car: "Red", slower: 1)
        )
        var project = Project(
            inputs: [videos.data(visit, copy: nil)],
            displayObjects: [DisplayObject(label: "C", inputID: nil, frame: .full, kind: .timer(TimerParams()))])
        let id = project.inputs[0].id
        project.displayObjects[0].inputID = id
        project.displayObjects[0].kind = .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest))
        let plain = try await videos.load(project)
        try #require(plain.personalBests[id] != nil)
        #expect(plain.logbookLapKeys.isEmpty && !plain.hasLapsToReadAnew { _ in .asInTheFile })
        let smoothed = SessionReading(mapping: .init(), processing: DataProcessing(smoothingSeconds: 3))
        #expect(!plain.hasLapsToReadAnew { _ in smoothed }, "it does not follow")

        project.useLogbookProcessing(id, copy: DataProcessing())
        let following = try await videos.load(project, reusing: plain)
        #expect(following.logbookLapKeys == [best.id: ""])
        #expect(following.hasLapsToReadAnew { $0 == best.id ? smoothed : nil })
        #expect(!following.hasLapsToReadAnew { _ in nil })
        try videos.logbook.saveCars([Car(name: "Blue", processing: DataProcessing(smoothingSeconds: 3))])
        let after = try await videos.load(project, reusing: following)
        #expect(!after.hasLapsToReadAnew { $0 == best.id ? smoothed : nil })
        #expect(
            try #require(after.personalBests[id]?.channels[.speed]?.max())
                < #require(following.personalBests[id]?.channels[.speed]?.max()))
    }

    /// A video saved before may follow its session's mapping, or its laps, and has settings of its own all the same:
    /// what the other session's car has smoothed since is not in the lap it draws.
    @Test(arguments: [true, false]) func aVideoOfBeforeDrawsAnotherSessionsLapAsItDid(mapping: Bool) async throws {
        let videos = VideoMappingReadingTests()
        defer { try? FileManager.default.removeItem(at: videos.directory) }
        var visit = try videos.session("own.csv", car: "Red", slower: 1)
        visit.lapTiming = .file(sectors: SectorSpec())
        let best = try videos.session("best.csv", car: "Blue")
        var own = videos.data(visit, copy: mapping ? VideoMappingReadingTests.none : nil)
        if !mapping {
            let setup = try #require(SessionLapSetup(of: visit, definition: nil))
            own.changeDataSettings {
                $0.followsLogbookLaps = true
                $0.takeLaps(setup)
            }
        }
        var project = videos.video(of: own, against: best)
        // As its file says it: the step of schema 23 leaves it with its own.
        project = try Self.asSchema22(project)
        let settings = try #require(project.inputs[0].dataSettings)
        try #require(!settings.followsLogbookProcessing && settings.followsLogbookLaps == !mapping)
        try #require((settings.logbookMapping != nil) == mapping)
        let id = project.inputs[0].id
        let before = try await videos.load(project)
        try #require(before.personalBests[id] != nil && before.coaching[id] != nil)
        let blue = DataProcessing(smoothingSeconds: 3)
        try videos.logbook.saveCars([Car(name: "Blue", processing: blue)])
        #expect(!before.hasLapsToReadAnew { _ in SessionReading(mapping: .init(), processing: blue) })
        for after in [try await videos.load(project), try await videos.load(project, reusing: before)] {
            #expect(after.personalBests[id]?.channels == before.personalBests[id]?.channels)
            #expect(after.coaching[id]?.reference.channels == before.coaching[id]?.reference.channels)
        }
        // It would be seen: following, the lap is the smoothed one.
        project.useLogbookProcessing(id, copy: DataProcessing())
        #expect(
            try await videos.load(project).personalBests[id]?.channels[.speed]
                != before.personalBests[id]?.channels[.speed])
    }

    private static func asSchema22(_ project: Project) throws -> Project {
        var root = try #require(
            try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 22
        return try Project.decode(try JSONSerialization.data(withJSONObject: root))
    }
}
