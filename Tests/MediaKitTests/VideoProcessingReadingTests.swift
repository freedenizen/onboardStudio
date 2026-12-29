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
        #expect(new.readingKey == old.readingKey)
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
}
