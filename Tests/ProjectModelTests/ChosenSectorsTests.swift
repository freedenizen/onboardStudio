import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// Sectors a file recorded gates for count until the circuit's are chosen (#934): three equal parts are what a
/// circuit has that nobody chose any for, so that they were chosen is noted.
@Suite("A circuit's chosen sectors, and a file's own (#934)")
struct ChosenSectorsTests {
    typealias Folders = TrackLibraryBuiltInTests.Folders
    static let gates = TrackLibraryTimingTests.gates
    static let line = VideoLapFollowingTests.line
    static let thirds = SectorSpec()

    static func object(_ value: some Encodable) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: - On the session

    @Test func aTimingSaysWhereItsSectorsAreFrom() throws {
        let timing = SessionTiming.file(sectors: nil).split(byFileGates: Self.gates)
        #expect(timing.hasFileSectors && timing.sectors == Self.gates.cut)
        #expect(try Self.object(timing)["sectorsFrom"] as? String == "file")
        #expect(try JSONDecoder().decode(SessionTiming.self, from: JSONEncoder().encode(timing)) == timing)
        // Of every other nothing is written: a session of an earlier build is saved as it was.
        let other = SessionTiming.circuit(Self.line, sectors: Self.gates)
        #expect(try Self.object(other)["sectorsFrom"] == nil && !other.hasFileSectors)
        #expect(try JSONDecoder().decode(SessionTiming.self, from: JSONEncoder().encode(other)) == other)
    }

    @Test func otherSectorsAreNotTheFilesAnyMore() {
        var timing = SessionTiming.file(sectors: nil).split(byFileGates: Self.gates)
        let again = SessionTiming.own(Self.line, sectors: Self.gates).keepingFileSectors(of: timing)
        #expect(again.hasFileSectors, "timed by another line, and split as before")
        #expect(!SessionTiming.own(Self.line, sectors: Self.thirds).keepingFileSectors(of: timing).hasFileSectors)
        #expect(!SessionTiming.own(Self.line, sectors: Self.gates).keepingFileSectors(of: nil).hasFileSectors)
        timing.sectors = Self.thirds
        #expect(!timing.hasFileSectors)
    }

    /// The file's until the circuit has some, three equal parts too if those were chosen; and a session noted with
    /// no word of a file, as every one of an earlier build is, has the circuit's as ever.
    @Test func aSessionHasItsFilesSectorsUntilTheCircuitsAreChosen() {
        var definition = TrackLibraryTimingTests.fresh
        var entry = VideoLapFollowingTests.entry(SessionTiming.file(sectors: nil).split(byFileGates: Self.gates))
        #expect(entry.sectorsToHave(from: definition).cut == Self.gates.cut)
        #expect(entry.sectorsToHave(from: nil).cut == Self.gates.cut)
        definition.choose(Self.thirds)
        #expect(entry.sectorsToHave(from: definition).cut == Self.thirds)
        definition.choose(SectorSpec(mode: .equalDistance, count: 4))
        #expect(entry.sectorsToHave(from: definition).count == 4)
        definition.choose(nil)
        entry.lapTiming = .file(sectors: Self.gates)
        #expect(entry.sectorsToHave(from: definition).cut == Self.thirds)
    }

    // MARK: - At the circuit

    @Test func threeEqualPartsAreChosenOrNobodyChose() throws {
        var definition = TrackLibraryTimingTests.fresh
        #expect(!definition.hasChosenSectors && !definition.hasGeometry)
        #expect(try Self.object(definition)["sectorsChosen"] == nil, "a file of before is written as it was")
        definition.choose(Self.thirds)
        #expect(definition.hasChosenSectors && definition.hasGeometry && definition.sectors == Self.thirds)
        #expect(try Self.object(definition)["sectorsChosen"] as? Bool == true)
        let read = try JSONDecoder().decode(TrackDefinition.self, from: JSONEncoder().encode(definition))
        #expect(read == definition)
        // Any other says so itself.
        definition.choose(Self.gates)
        #expect(definition.hasChosenSectors)
        #expect(try Self.object(definition)["sectorsChosen"] == nil)
        definition.choose(nil)
        #expect(!definition.hasChosenSectors && definition.sectors == Self.thirds)
    }

    @Test func theLibraryKeepsThatTheyWereAndPutsItBack() throws {
        let folders = try Folders()
        let library = folders.library
        try library.setTiming(line: Self.line, sectors: Self.thirds, id: "Q1") { TrackLibraryTimingTests.fresh }
        #expect(library.definition(id: "Q1")?.hasChosenSectors == true)
        // The video's own way of keeping a circuit says nothing of it: the choice stands.
        var setup = TrackLibraryTimingTests.fresh
        setup.startFinish = Self.line
        try library.saveSetup(setup)
        #expect(library.definition(id: "Q1")?.hasChosenSectors == true)
        try library.setTiming(line: nil, sectors: nil, removingSectors: true, id: "Q1")
        #expect(library.definition(id: "Q1")?.hasChosenSectors != true)
    }

    // MARK: - A definition that cannot be read

    /// A video takes nothing from it, where it would else lose its turns and its edges for a circuit with none.
    @Test func aDefinitionThatCannotBeReadIsNotACircuitWithNone() throws {
        let folders = try Folders()
        let library = folders.library
        #expect(try library.definitionIfReadable(id: "Q1") == nil)
        try folders.ship(TrackLibraryTimingTests.shipped)
        #expect(try library.definitionIfReadable(id: "Q1") == library.definition(id: "Q1"))
        try library.setTiming(line: Self.line, sectors: nil, id: "Q1")
        #expect(try library.definitionIfReadable(id: "Q1") == library.definition(id: "Q1"))
        try Data("not a definition".utf8).write(to: library.url(for: "Q1"))
        #expect(throws: (any Error).self) { try library.definitionIfReadable(id: "Q1") }
        let entry = VideoLapFollowingTests.entry(.circuit(Self.line))
        #expect(SessionLapSetup(of: entry, definitions: library.definitionIfReadable) == nil)
        try library.remove(id: "Q1")
        #expect(SessionLapSetup(of: entry, definitions: library.definitionIfReadable)?.lapLine == Self.line)
    }
}
