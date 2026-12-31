import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/schema-22.onboardproj`, written by the build before a video could follow how the Logbook works on
/// a session's data (#935): a file smoothed and resampled in the video with two calculated fields, and one smoothed
/// whose laps follow the Logbook. Both are read as that build did, their positions with the rest.
@Suite("A project saved at schema 22, read (#935)", .serialized)
struct Schema22ProjectTests {
    static let location = ProjectLocation(TrackDayImportTests.fixtures.appending(path: "schema-22.onboardproj"))

    static func load(_ project: Project) async throws -> ProjectCompiler.LoadedProject {
        try await Schema21ProjectTests().load(project)
    }

    /// The numbers were printed by the build at schema 22 (main at f0801fcc). The fixture's data is invented.
    @Test func itIsReadAsThatBuildReadIt() async throws {
        let text = try String(contentsOf: Self.location.jsonURL, encoding: .utf8)
        #expect(text.contains("\"schemaVersion\" : 22") && !text.contains("followsLogbookProcessing"))
        let project = try Self.location.load()
        #expect(project.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 23)
        let settings = project.dataInputs.compactMap(\.dataSettings)
        #expect(settings.map(\.smoothingSeconds) == [3, 1.5] && settings.map(\.resampleHertz) == [5, nil])
        #expect(settings.allSatisfy { !$0.followsLogbookProcessing && $0.logbookEntryID != nil })

        let loaded = try await Self.load(project)
        let sessions = try project.dataInputs.map { try #require(loaded.sessions[$0.id]) }
        let starts = sessions.map { $0.laps.map { Int(($0.start * 1000).rounded()) } }
        #expect(starts == [[0, 11965, 53104, 95055, 138_854], [0, 41200, 85800, 127_000]])
        #expect(sessions.map(\.positionsWorkedOn) == [true, true])
        func expect(_ channel: Channel?, _ count: Int, _ sum: Double, _ peak: Double) throws {
            let channel = try #require(channel)
            #expect(channel.values.count == count)
            #expect(abs(channel.values.reduce(0, +) - sum) < 1e-3)
            #expect(abs(try #require(channel.maxValue) - peak) < 1e-6)
        }
        try expect(sessions[0][.speed], 841, 23570.318698, 39.693277653)
        try expect(sessions[0][.latitude], 841, 33252.961382, 39.54033)
        try expect(sessions[0][.aux("kph")], 841, 84853.147313, 142.895799552)
        try expect(sessions[0][.aux("half")], 841, 42426.573657, 71.447899776)
        try expect(sessions[1][.speed], 842, 23608.274288, 40.00113920)
        try expect(sessions[1][.distance], 842, 1968291.705995, 4674.412673567)
        #expect(sessions[1][.heading] == nil)
    }

    /// The same though the file says that it follows, which no build of schema 22 did: the step pins it.
    @Test func nothingInTheFileOrTheLogbookHasItFollow() async throws {
        let raw = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: Self.location.jsonURL))
        try #require(raw.schemaVersion == 22)
        let text = try String(contentsOf: Self.location.jsonURL, encoding: .utf8)
            .replacing("\"logbookEntryID\"", with: "\"followsLogbookProcessing\" : true, \"logbookEntryID\"")
        var project = try Project.decode(Data(text.utf8))
        #expect(project.followProcessing { _ in DataProcessing(smoothingSeconds: 0) }.isEmpty)
        #expect(!ProjectCompiler.needsRecompile(from: Schema21ProjectTests.pinned(raw), to: project))
        let (before, now) = (try await Self.load(raw), try await Self.load(project))
        for (id, old) in before.sessions {
            #expect(now.sessions[id]?.laps == old.laps && now.sessions[id]?.channels == old.channels)
        }
        try await Schema18ProjectTests.expectTheSameFrames(now, as: before)
        // Told to follow with the settings it has, it leaves the positions: the above is no accident.
        for index in project.inputs.indices {
            project.inputs[index].changeDataSettings { $0.followProcessing($0.processing) }
        }
        let following = try await Self.load(project)
        for (id, old) in before.sessions {
            #expect(following.sessions[id]?[.latitude] != old[.latitude])
            #expect(following.sessions[id]?.positionsWorkedOn == false)
        }
    }
}
