import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/schema-19.onboardproj`, written by the build before a video could follow the Logbook's
/// attribute mapping (#933): a file mapped by itself, one by itself and by the video, both entered in a
/// Logbook. It is read and drawn as that build did, whatever the Logbook has for its sessions and cars.
@Suite("A project saved at schema 19, compiled (#933)")
struct Schema19ProjectTests {
    static let location = ProjectLocation(
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/schema-19.onboardproj"))
    /// What Settings had: a level the project's own two are set over.
    static let settings = AttributeMappingTable([
        "rpm": AttributeMapping(source: "throttle_pos"), "speed": AttributeMapping(sourceUnit: "mph"),
    ])

    static func before() throws -> Project {
        let project = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: location.jsonURL))
        try #require(project.schemaVersion == 19)
        return project
    }

    static func load(_ project: Project) async throws -> ProjectCompiler.LoadedProject {
        let loaded = try await ProjectCompiler.load(project, location: location, globalAttributeMappings: settings)
        #expect(loaded.problems.isEmpty)
        return loaded
    }

    static func expectTheSameReading(
        _ now: ProjectCompiler.LoadedProject, as before: ProjectCompiler.LoadedProject
    ) throws {
        #expect(now.sessions.count == 2 && before.sessions.count == 2)
        for (id, old) in before.sessions {
            let new = try #require(now.sessions[id])
            #expect(new.channels == old.channels && new.mappingKey == old.mappingKey)
            #expect(new.laps == old.laps && new.mappedByUser == old.mappedByUser)
        }
    }

    /// Against the numbers in the file, not another reading of it: the speed column says 20 first, which the
    /// first file's own mapping calls km/h and Settings, for the second, mph.
    @Test func eachFileIsReadThroughItsOwnMappingThenTheVideosThenSettings() async throws {
        let project = try Self.location.load()
        let loaded = try await Self.load(project)
        let first = try #require(loaded.sessions[project.dataInputs[0].id])
        let second = try #require(loaded.sessions[project.dataInputs[1].id])
        #expect(first[.speed]?.values.first == TelemetryUnit.kilometersPerHour.convert(20, to: .metersPerSecond))
        #expect(second[.speed]?.values.first == TelemetryUnit.milesPerHour.convert(20, to: .metersPerSecond))
        #expect(first[.lateralG]?.values.first == 0.49, "the video's: the longitudinal column")
        #expect(second[.lateralG]?.values.first == -0.5, "its own: the combined column, turned round")
        #expect(first[.rpm]?.values.first == 60 && second[.rpm]?.values.first == 60, "Settings': the throttle column")
    }

    @Test func itIsReadAndDrawnAsItWas() async throws {
        let now = try Self.location.load()
        #expect(now.schemaVersion == Project.currentSchemaVersion)
        #expect(try !ProjectCompiler.needsRecompile(from: Self.before(), to: now))
        let (old, new) = (try await Self.load(try Self.before()), try await Self.load(now))
        try Self.expectTheSameReading(new, as: old)
        try await Schema18ProjectTests.expectTheSameFrames(new, as: old)
    }

    /// A new video given the same files, mappings and overlays: until something in it follows the
    /// Logbook, nothing of a new project differs.
    @Test func aNewProjectWithTheSameFilesIsTheSame() async throws {
        let before = try Self.before()
        var fresh = Project()
        #expect(fresh.schemaVersion == Project.currentSchemaVersion)
        fresh.inputs = before.inputs
        fresh.displayObjects = before.displayObjects
        fresh.settings.attributeMappings = before.settings.attributeMappings
        let (old, new) = (try await Self.load(before), try await Self.load(fresh))
        try Self.expectTheSameReading(new, as: old)
        try await Schema18ProjectTests.expectTheSameFrames(new, as: old)
    }

    /// The sessions it was entered as, their cars and all sessions are given mappings after it was saved.
    @Test func aMappingInTheLogbookNeverReachesIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "schema-19-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let logbook = Logbook(directory: directory)
        let project = try Self.location.load()
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(directory) {
            let old = try await Self.load(try Self.before())
            for (input, car) in zip(project.dataInputs, ["Red", "Blue"]) {
                var entry = try LogbookEntry.make(
                    session: try #require(old.sessions[input.id]), file: Self.location.resolve(input.source),
                    importerID: "racechrono-csv", circuitID: nil, car: car)
                entry.id = try #require(input.dataSettings?.logbookEntryID)
                try logbook.save(entry)
            }
            let metres = AttributeMappingTable(["speed": AttributeMapping(source: "rpm", sourceUnit: "m/s")])
            let first = try #require(project.dataInputs[0].dataSettings?.logbookEntryID)
            try logbook.changeMappings([
                .init(at: .car("Red"), rows: metres.rows), .init(at: .car("Blue"), rows: metres.rows),
                .init(at: .session(first), rows: ["lateralG": AttributeMapping(source: "rpm")]),
            ])
            let entry = try #require(logbook.entry(id: first))
            try #require(logbook.mappings(allSessions: Self.settings).inForce(for: entry)["speed"].source == "rpm")
            // Opened from the file, as after the change.
            let new = try await Self.load(try Self.location.load())
            try Self.expectTheSameReading(new, as: old)
            try await Schema18ProjectTests.expectTheSameFrames(new, as: old)
        }
    }
}
