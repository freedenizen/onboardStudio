import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// A video's data file that follows its session's laps in the Logbook (#934): what it copies, when, and that
/// no file of a project saved before does.
@Suite("A video's data file follows the Logbook's laps (#934)")
struct VideoLapFollowingTests {
    static let session = UUID()
    static let line = LapLineSpec(latitude: 10, longitude: 20)
    static let moved = LapLineSpec(latitude: 10.001, longitude: 20)
    static let gates = SectorSpec(mode: .manual, lines: [moved])

    static func entry(
        _ timing: SessionTiming?, runs: RunLines? = nil, configuration: String? = nil
    ) -> LogbookEntry {
        var entry = LogbookEntry(
            id: session, file: .init(path: "/x.csv", contentHash: "", byteCount: 0, importerID: "csv"))
        entry.circuitID = "Q1"
        entry.configuration = configuration
        entry.lapTiming = timing
        entry.runLines = runs
        return entry
    }

    static func definition(_ names: [String], byHand: Bool = false) -> TrackDefinition {
        TrackDefinition(
            circuitID: "Q1", name: "Ring", latitude: 10, longitude: 20, cornerLabels: names, turnsSetByHand: byHand)
    }

    static func input(follows: Bool = true, _ change: (inout DataInputSettings) -> Void = { _ in }) -> Input {
        var settings = DataInputSettings()
        settings.logbookEntryID = session
        settings.followsLogbookLaps = follows
        change(&settings)
        return Input(label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
    }

    static func setup(_ timing: SessionTiming?, _ definition: TrackDefinition? = nil) throws -> SessionLapSetup {
        try #require(SessionLapSetup(of: entry(timing), definition: definition))
    }

    // MARK: - What is copied

    @Test func aSessionsSetupIsWhatTimedItsLaps() throws {
        let circuit = SessionLapSetup(
            of: Self.entry(.circuit(Self.line, configuration: "Club", sectors: Self.gates), configuration: "Club"),
            definition: Self.definition(["1", "2"], byHand: true))
        #expect(circuit?.lapLine == Self.line && circuit?.runFinishLine == nil && circuit?.sectors == Self.gates.cut)
        #expect(circuit?.circuitID == "Q1" && circuit?.configuration == "Club")
        #expect(circuit?.cornerLabels == ["1", "2"] && circuit?.turnsSetByHand == true)
        // The file's own laps come with the file.
        #expect(try Self.setup(.file(sectors: SectorSpec(count: 4))).lapLine == nil)
        #expect(try Self.setup(.file(sectors: SectorSpec(count: 4))).sectors?.count == 4)
        #expect(try Self.setup(.own(Self.moved)).lapLine == Self.moved)
    }

    /// Nothing times it, or a build before did not note what does: there is nothing to copy.
    @Test func aSessionThatDoesNotSayHasNone() {
        #expect(SessionLapSetup(of: Self.entry(nil), definition: Self.definition(["1"])) == nil)
        var project = Project(inputs: [Self.input { $0.lapLine = Self.moved }])
        let before = project
        #expect(project.followLaps { _ in SessionLapSetup(of: Self.entry(nil), definition: nil) }.isEmpty)
        #expect(project == before)
    }

    @Test func aSessionInRunsHasTheirLinesAndNoSectors() throws {
        let runs = RunLines(start: Self.line, finish: Self.moved)
        let setup = try #require(SessionLapSetup(of: Self.entry(nil, runs: runs), definition: nil))
        #expect(setup.lapLine == Self.line && setup.runFinishLine == Self.moved && setup.sectors == nil)
        var project = Project(inputs: [Self.input { $0.sectors = Self.gates }])
        #expect(project.followLaps { _ in setup }.first?.parts == [.laps, .circuit])
        let settings = try #require(project.dataInputs[0].dataSettings)
        #expect(settings.timesRuns && settings.sectors == Self.gates)
        #expect(RunLines(settings) == runs)
    }

    /// Noted without its sectors: the times it keeps are cut in a way nobody wrote down, a video's as a rule. Three
    /// equal parts would be a guess, and would take that cut out of the video that has it.
    @Test func sectorsThatAreNotNotedAreLeftAsTheyAre() throws {
        let setup = try Self.setup(.circuit(Self.line))
        #expect(setup.sectors == nil)
        var project = Project(inputs: [Self.input { $0.sectors = Self.gates }])
        #expect(project.followLaps { _ in setup }.map(\.parts) == [[.laps, .circuit]])
        #expect(project.dataInputs[0].dataSettings?.sectors == Self.gates)
        // Once they are, they are taken; three equal parts too.
        let noted = try Self.setup(.circuit(Self.line, sectors: SectorSpec()))
        #expect(project.followLaps { _ in noted }.map(\.parts) == [[.sectors]])
        #expect(project.dataInputs[0].dataSettings?.sectors == SectorSpec())
    }

    // MARK: - Taking it

    @Test func aFollowerTakesEachPartOnce() throws {
        var project = Project(inputs: [Self.input()])
        let first = try Self.setup(.circuit(Self.line, sectors: Self.gates), Self.definition(["1"]))
        #expect(project.followLaps { _ in first }.map(\.parts) == [[.laps, .sectors, .circuit, .turns]])
        let taken = project
        #expect(project.followLaps { _ in first }.isEmpty && project == taken)
        // Each on its own.
        var next = first
        next.lapLine = Self.moved
        #expect(project.followLaps { _ in next }.map(\.parts) == [[.laps]])
        next.sectors = SectorSpec(count: 5)
        #expect(project.followLaps { _ in next }.map(\.parts) == [[.sectors]])
        next.turnNames = []
        next.cornerLabels = ["One"]
        #expect(project.followLaps { _ in next }.map(\.parts) == [[.turns]])
        next.configuration = "Club"
        #expect(project.followLaps { _ in next }.map(\.parts) == [[.circuit]])
        let settings = try #require(project.dataInputs[0].dataSettings)
        #expect(settings.lapLine == Self.moved && settings.sectors.count == 5 && settings.cornerLabels == ["One"])
        #expect(settings.configuration == "Club")
        // The Logbook goes back to the file's laps, and the line goes with it.
        #expect(project.followLaps { _ in try? Self.setup(.file()) }.first?.parts.contains(.laps) == true)
        #expect(project.dataInputs[0].dataSettings?.lapLine == nil)
    }

    /// Gates left over from another way of splitting divide nothing: the file is not changed for them.
    @Test func gatesThatSplitNothingAreNoChange() throws {
        var project = Project(inputs: [
            Self.input {
                $0.circuitID = "Q1"
                $0.sectors = SectorSpec(mode: .equalDistance, count: 3, lines: [Self.moved])
            }
        ])
        let before = project
        #expect(project.followLaps { _ in try? Self.setup(.file(sectors: SectorSpec())) }.isEmpty)
        #expect(project == before)
    }

    @Test func edgesInTheSamePlacesAreNoChange() throws {
        let edges = TrackRoadModelTests.edges
        var definition = Self.definition([])
        definition.edges = edges
        var project = Project(inputs: [Self.input { $0.circuitID = "Q1" }])
        #expect(project.followLaps { _ in try? Self.setup(.file(), definition) }.map(\.parts) == [[.edges]])
        let taken = project
        #expect(taken.dataInputs[0].dataSettings?.trackEdges?.isSamePlaces(as: edges) == true)
        #expect(project.followLaps { _ in try? Self.setup(.file(), definition) }.isEmpty && project == taken)
        definition.edges = nil
        #expect(project.followLaps { _ in try? Self.setup(.file(), definition) }.map(\.parts) == [[.edges]])
        #expect(project.dataInputs[0].dataSettings?.trackEdges == nil)
    }

    @Test func onlyFollowersOfASessionInTheLogbookTakeIt() throws {
        let own = Self.input(follows: false) { $0.lapLine = Self.moved }
        let gone = Self.input { ($0.logbookEntryID, $0.lapLine) = (UUID(), Self.moved) }
        let without = Self.input { ($0.logbookEntryID, $0.lapLine) = (nil, Self.moved) }
        // Another logger's file kept beside the session is not the session's.
        let beside = Self.input {
            ($0.logbookEntryID, $0.joinedLogbookEntryID, $0.lapLine) = (nil, Self.session, Self.moved)
        }
        var project = Project(inputs: [own, gone, without, beside, Self.input()])
        let before = project
        let setup = try Self.setup(.circuit(Self.line))
        let changes = project.followLaps { $0 == Self.session ? setup : nil }
        #expect(changes.map(\.input) == [before.inputs[4].id])
        #expect(Array(project.inputs.prefix(4)) == Array(before.inputs.prefix(4)))
    }

    /// Relinked to another file, it keeps the setup it has as the video's own; to a copy of the same, it follows.
    @Test func anotherFileStopsFollowing() throws {
        let first = try Self.setup(.circuit(Self.line, sectors: Self.gates))
        let next = try Self.setup(.circuit(Self.moved))
        for (match, follows) in [(FileContents.Match.other, false), (.session, true), (.asBefore, true)] {
            var project = Project(inputs: [Self.input()])
            _ = project.followLaps { _ in first }
            _ = project.inputs[0].relinkMapping(match, inForce: nil)
            let settings = try #require(project.inputs[0].dataSettings)
            #expect(settings.followsLogbookLaps == follows && settings.logbookEntryID == Self.session)
            #expect(settings.lapLine == Self.line && settings.sectors == Self.gates.cut)
            #expect(project.followLaps { _ in next }.isEmpty != follows)
        }
    }

    // MARK: - The step from schema 21

    static func root(_ project: Project) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: project.encoded()) as? [String: Any])
    }

    /// Written by the build before (`Tests/Fixtures/README.md`): one file timed and split in the video, one by
    /// its own laps, both entered in a Logbook, which says nothing about following it.
    @Test func aProjectSavedAtSchema21KeepsItsOwnSetup() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/schema-21.onboardproj/project.json")
        let saved = try Data(contentsOf: fixture)
        #expect(String(bytes: saved, encoding: .utf8)?.contains("followsLogbookLaps") == false)
        let raw = try JSONDecoder().decode(Project.self, from: saved)
        #expect(raw.schemaVersion == 21)
        let opened = try Project.decode(saved)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 22)
        let settings = opened.dataInputs.compactMap(\.dataSettings)
        #expect(settings.count == 2 && settings.allSatisfy { $0.logbookEntryID != nil && !$0.followsLogbookLaps })
        #expect(settings[0].lapLine != nil && settings[0].sectors.mode == .manual && !settings[0].turnNames.isEmpty)
        // Nothing but the version is changed by opening it, and the step does it: a file that said otherwise is
        // the same project. That its processing is to be asked about (#935) is no setting, and a data file is
        // pinned to the laps its build read in a RaceChrono CSV of a resumed session (#1004) and to the video's
        // own traffic marks (#937).
        var expected = raw
        expected.schemaVersion = Project.currentSchemaVersion
        for index in expected.inputs.indices {
            expected.inputs[index].changeDataSettings {
                ($0.isProcessingUnanswered, $0.legacyLapsAcrossStops) = (true, true)
                $0.legacyOwnTraffic = true
            }
        }
        #expect(opened == expected)
        let following = try #require(String(bytes: saved, encoding: .utf8))
            .replacing("\"logbookEntryID\"", with: "\"followsLogbookLaps\" : true, \"logbookEntryID\"")
        let read = try JSONDecoder().decode(Project.self, from: Data(following.utf8))
        #expect(read.dataInputs.compactMap { $0.dataSettings?.followsLogbookLaps } == [true, true])
        #expect(try Project.decode(Data(following.utf8)) == expected)
        // Whatever its sessions are given in the Logbook, and after it was saved again.
        var again = try Project.decode(try opened.encoded())
        let setup = try Self.setup(.circuit(Self.line, sectors: Self.gates), Self.definition(["1"]))
        #expect(again.followLaps { _ in setup }.isEmpty && again == opened)
    }

    /// Whatever the file says: no build before could follow the Logbook's laps.
    @Test(arguments: [(21, false), (Project.currentSchemaVersion, true)])
    func aProjectThatSays21FollowsNothing(schema: Int, follows: Bool) throws {
        var root = try Self.root(Project(inputs: [Self.input { $0.lapLine = Self.line }]))
        root["schemaVersion"] = schema
        let settings = try Project.decode(try JSONSerialization.data(withJSONObject: root)).inputs[0].dataSettings
        #expect(settings?.followsLogbookLaps == follows)
        #expect(settings?.lapLine == Self.line && settings?.logbookEntryID == Self.session)
    }

    @Test func whetherItFollowsIsAlwaysWritten() throws {
        for follows in [true, false] {
            let text = String(bytes: try Project(inputs: [Self.input(follows: follows)]).encoded(), encoding: .utf8)
            #expect(text?.contains("\"followsLogbookLaps\" : \(follows)") == true)
        }
    }
}
