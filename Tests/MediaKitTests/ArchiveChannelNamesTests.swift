import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #921, from the project down: a RaceChrono archive's channels have names in a new project, and
/// keep the logger's numbers in one saved before, in everything the project draws.
@Suite("Archive channel names in projects (#921)")
struct ArchiveChannelNamesTests {
    static let archive = TrackDayImportTests.fixtures.appending(path: ".archives/named-channels.rcz")
    static let numbered = TrackDayImportTests.fixtures.appending(path: "session.rcz")
    static let location = ProjectLocation(URL(fileURLWithPath: "/tmp/x.onboardproj"))

    /// A project with the archive, its RPM mapped as a user of an earlier build had to, saved at
    /// `schema` and opened again.
    func opened(schema: Int, objects: [DisplayObject] = []) throws -> Project {
        let settings = DataInputSettings(
            attributeMappings: AttributeMappingTable(["rpm": AttributeMapping(source: "canbus_10024")]))
        let input = Input(label: "d", source: MediaReference(path: Self.archive.path), kind: .data(settings))
        var project = Project(inputs: [input], displayObjects: objects)
        for index in project.displayObjects.indices { project.displayObjects[index].inputID = input.id }
        project.schemaVersion = schema
        return try Project.decode(try project.encoded())
    }

    func load(_ project: Project, global: AttributeMappingTable = .init()) async throws -> TelemetrySession {
        let loaded = try await ProjectCompiler.load(
            project, location: Self.location, globalAttributeMappings: global)
        return try #require(loaded.sessions.values.first)
    }

    @Test func aProjectSavedBeforeHasTheNumbersAndItsMapping() async throws {
        let session = try await load(try opened(schema: 16))
        #expect(session[.rpm]?.name == "canbus_10024", "the mapping still names its column")
        #expect(session[.rpm]?.unit == TelemetryUnit.none, "with no unit the project did not have")
        #expect(session.sourceColumns.contains("canbus_1004") && !session.sourceColumns.contains("gear"))
        #expect(session[.gear] == nil && session[.throttle] == nil, "a gauge that was empty stays so")
        #expect(session[.canbus("1004")] != nil && session[.aux("channel_10025")] != nil)
    }

    @Test func aNewProjectHasTheNames() async throws {
        let project = Project(inputs: [
            Input(label: "d", source: MediaReference(path: Self.archive.path), kind: .data(DataInputSettings()))
        ])
        let session = try await load(project)
        #expect(session[.rpm]?.name == "rpm" && session[.rpm]?.unit == .rpm)
        #expect(session[.gear] != nil && session[.throttle] != nil)
        #expect(session.mappedByUser.isEmpty)
    }

    /// Settings' mapping for all projects was made when the column was a number.
    @Test func theMappingInSettingsStillFindsItsColumn() async throws {
        let project = Project(inputs: [
            Input(label: "d", source: MediaReference(path: Self.archive.path), kind: .data(DataInputSettings()))
        ])
        let global = AttributeMappingTable([
            "oilTemperature": AttributeMapping(source: "channel_10066"),
            "rpm": AttributeMapping(source: "canbus_10024"),
        ])
        let session = try await load(project, global: global)
        #expect(session[.oilTemperature]?.name == "engine_oil_temp")
        #expect(session[.rpm]?.name == "rpm")
    }

    /// A template's gauge on `canbus:10024` moves to the RPM once the data is read; the same gauge
    /// in a project saved before stays on the number, which its data still has.
    @Test func aTemplatesObjectMovesToTheNameAndASavedProjectsDoesNot() async throws {
        let bar = DisplayObject(
            label: "Revs", inputID: nil, frame: .full, kind: .bar(BarParams(channel: "canbus:10024")))
        for (schema, channel) in [(Project.currentSchemaVersion, "rpm"), (16, "canbus:10024")] {
            var project = try opened(schema: schema, objects: [bar])
            let loaded = try await ProjectCompiler.load(
                project, location: Self.location, globalAttributeMappings: .init())
            project.bindEmptyChannels(loaded.channelSummaries)
            guard case .bar(let params) = project.displayObjects.first?.kind else {
                Issue.record("no bar")
                return
            }
            #expect(params.channel == channel, "schema \(schema)")
        }
    }

    /// The Logbook's sessions a project draws beside its own — the personal best, a coaching
    /// reference — are read as the project reads its data, so a Corner Callout keeps its words.
    @Test func whatASavedProjectDrawsFromTheLogbookKeepsTheNumbersToo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "names-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = try RCZImporter().importSession(at: Self.archive)
        let entry = try LogbookEntry.make(
            session: session, file: Self.archive, importerID: RCZImporter.id, circuitID: nil)
        try Logbook(directory: folder).save(entry)
        #expect(LogbookReferences.load(entry, mapping: AttributeMappingTable(), tracks: nil)?[.rpm] != nil)
        #expect(LogbookReferences.loadForVideo(entry, mapping: .init(), numberedChannels: true)?[.rpm] == nil)

        let timer = DisplayObject(
            label: "D", inputID: nil, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(folder) {
            for saved in [false, true] {
                var settings = DataInputSettings()
                settings.legacyNumberedChannels = saved
                settings.circuitID = LogbookFilter.circuitKey(of: entry)
                let input = Input(label: "d", source: MediaReference(path: Self.numbered.path), kind: .data(settings))
                var object = timer
                object.inputID = input.id
                var project = Project(inputs: [input], displayObjects: [object])
                project.coaching = CoachingSettings(
                    dataInputID: input.id, lap: 1, reference: .logbook(entryID: entry.id, lap: 1))
                let loaded = try await ProjectCompiler.load(project, location: Self.location)
                let best = try #require(loaded.personalBests[input.id])
                #expect((best.channels[.throttle] == nil) == saved)
                let sessions = loaded.sessions
                let track = CoachingTracks.make(for: project, sessions: sessions, previous: nil)[input.id]
                #expect((try #require(track).reference.channels[.throttle] == nil) == saved)
            }
        }
    }
}
