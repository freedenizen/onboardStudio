import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/schema-23.onboardproj`, written by the build before a video could follow how its session's loggers
/// are lined up in the Logbook (#936): a GPS logger's file, and an ECU's beside it twice, once put somewhere by hand
/// with a mapping and smoothing of its own, once as it was added. They are read, and lie, as that build had them.
@Suite("A project saved at schema 23, compiled (#936)", .serialized)
struct Schema23ProjectTests {
    static let location = ProjectLocation(TrackDayImportTests.fixtures.appending(path: "schema-23.onboardproj"))

    static func load(_ project: Project) async throws -> ProjectCompiler.LoadedProject {
        let loaded = try await ProjectCompiler.load(
            project, location: location, globalAttributeMappings: AttributeMappingTable())
        #expect(loaded.problems.isEmpty)
        return loaded
    }

    /// The numbers were printed by the build at schema 23 (main at 09dd6164). The fixture's data is invented.
    @Test func itIsReadAndLiesAsThatBuildHadIt() async throws {
        let text = try String(contentsOf: Self.location.jsonURL, encoding: .utf8)
        #expect(text.contains("\"schemaVersion\" : 23") && !text.contains("followsLogbookLineUp"))
        let project = try Self.location.load()
        #expect(project.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 24)
        #expect(project.dataInputs.map(\.sync.startPositionInInput) == [30, 15.2, 0])
        #expect(project.dataInputs.map(\.sync.offsetInProject) == [0.5, 0.5, 0])
        #expect(project.dataInputs.allSatisfy { !project.takesSyncFromLogbook($0.id) })
        // Its two loggers' files are asked about, once.
        #expect(project.dataInputs.map { $0.dataSettings?.isLineUpUnanswered } == [false, true, true])

        let loaded = try await Self.load(project)
        let sessions = try project.dataInputs.map { try #require(loaded.sessions[$0.id]) }
        func expect(_ channel: Channel?, _ count: Int, _ sum: Double, _ peak: Double) throws {
            let channel = try #require(channel)
            #expect(channel.values.count == count && abs(channel.values.reduce(0, +) - sum) < 1e-3)
            #expect(abs(try #require(channel.maxValue) - peak) < 1e-6)
        }
        try expect(sessions[0][.rpm], 901, 4_167_537, 7546)
        try expect(sessions[1][.rpm], 1201, 5_354_134.00873, 7528.555555556)
        try expect(sessions[1][.oilPressure], 1201, 60071.402381, 94.975)
        try expect(sessions[2][.throttle], 1201, 60070.1, 95)
        #expect(sessions[1][.throttle] == nil && sessions[2][.oilPressure] == nil)
    }

    /// The same though the file says that its loggers follow, which no build of schema 23 did: the step pins it.
    /// Without the step this fails, in where they lie and in the frames.
    @Test func nothingInTheFileOrTheLogbookHasItFollow() async throws {
        let raw = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: Self.location.jsonURL))
        try #require(raw.schemaVersion == 23)
        let lineUp = "{ \"offset\" : 17.5, \"origin\" : \"byHand\" }"
        let text = try String(contentsOf: Self.location.jsonURL, encoding: .utf8)
            .replacing(
                "\"joinedLogbookEntryID\"",
                with: "\"followsLogbookLineUp\" : true, \"logbookLineUp\" : \(lineUp), \"joinedLogbookEntryID\"")
        var project = try Project.decode(Data(text.utf8))
        // As an open window has it, after an edit and with what the Logbook says.
        project.seatLoggers()
        #expect(project.followLoggers { _ in LoggerLineUp(offset: 17, origin: .byHand) }.isEmpty)
        #expect(project.inputs.map(\.sync) == raw.inputs.map(\.sync))
        #expect(!ProjectCompiler.needsRecompile(from: Schema21ProjectTests.pinned(raw), to: project))
        let (before, now) = (try await Self.load(raw), try await Self.load(project))
        for (id, old) in before.sessions { #expect(now.sessions[id]?.channels == old.channels) }
        try await Schema18ProjectTests.expectTheSameFrames(now, as: before)

        // Told to follow, the one put by hand moves, so the fixture would show it.
        let placed = project.dataInputs[1].id
        project.useLogbookLineUp(placed, copy: LoggerLineUp(offset: 17.5, origin: .byHand))
        #expect(project.input(placed)?.sync.startPositionInInput == 12.5)
        #expect(ProjectCompiler.needsRecompile(from: Schema21ProjectTests.pinned(raw), to: project))
        let moved = try await Schema18ProjectTests.overlays(ProjectCompiler.compile(Self.load(project)), at: 1.2)
        #expect(try await moved != Schema18ProjectTests.overlays(ProjectCompiler.compile(before), at: 1.2))
    }

    /// Whose the line-up is reads no file again and builds nothing: only where it puts the file does.
    @Test func whoseTheLineUpIsAloneChangesNoRender() throws {
        let project = try Self.location.load()
        var other = project
        let id = project.dataInputs[1].id
        // The place it has: 30 in the one file is 15.2 in the other.
        other.useLogbookLineUp(id, copy: LoggerLineUp(offset: 14.8, origin: .byHand))
        #expect(other != project && !ProjectCompiler.needsRecompile(from: project, to: other))
    }

    /// Read through its session's mapping, a row that names a column of the first file says nothing of the ECU's.
    @Test func aLoggerThatFollowsIsReadAsTheLogbookReadsIt() async throws {
        var project = try Self.location.load()
        let id = project.dataInputs[2].id
        let table = AttributeMappingTable([
            ChannelRole.throttle.identifier: AttributeMapping(source: "MPH"),
            ChannelRole.oilPressure.identifier: AttributeMapping(source: "RPM"),
        ])
        let index = try #require(project.inputs.firstIndex { $0.id == id })
        project.inputs[index].changeDataSettings { $0.logbookMapping = table }
        let read = try #require(try await Self.load(project).sessions[id])
        #expect(read[.throttle] != nil && read[.oilPressure] != nil)
        // The same rows of the video's own are about this file, and take its column from the attribute.
        project.inputs[index].changeDataSettings { ($0.logbookMapping, $0.attributeMappings) = (nil, table) }
        #expect(try await Self.load(project).sessions[id]?[.throttle] == nil)
    }
}
