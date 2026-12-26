import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: a circuit's line and sectors are set and put back by themselves.
@Suite("A circuit's start/finish and sectors in the track library (#934)")
struct TrackLibraryTimingTests {
    typealias Folders = TrackLibraryBuiltInTests.Folders
    static let shipped = TrackLibraryBuiltInTests.shipped
    static let moved = LapLineSpec(latitude: 47.002, longitude: 11, headingDegrees: 88)
    static let gates = SectorSpec(mode: .manual, count: 2, lines: [LapLineSpec(latitude: 47.01, longitude: 11.01)])
    static let edges = TrackDefinitionEdgesTests.edges()
    static let plan = NextSessionPlan(experiments: [PlannedExperiment(cornerLabel: "3a", text: "Brake later.")])

    static func hasFile(_ library: TrackLibrary, _ id: String = "Q1") -> Bool {
        FileManager.default.fileExists(atPath: library.url(for: id).path)
    }

    static var fresh: TrackDefinition { TrackDefinition(circuitID: "Q1", name: "Test", latitude: 47, longitude: 11) }

    @Test func theRestOfTheCircuitStays() throws {
        let folders = try Folders()
        let library = folders.library
        var kept = Self.shipped
        kept.turnsSetByHand = true
        kept.plan = Self.plan
        kept.edges = Self.edges
        try library.save(kept)
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1")
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == Self.moved && now.sectors == Self.gates)
        #expect(now.turnNames == kept.turnNames && now.turnsSetByHand && now.plan == Self.plan)
        #expect(now.edges == Self.edges)
    }

    /// A line moved at a shipped circuit is the driver's own; put back, there is no copy of it left.
    @Test func undoAtAShippedCircuitIsTheShippedDefinitionAgain() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(Self.shipped)
        try library.setEdges(Self.edges, id: "Q1")
        let earlier = try #require(library.definition(id: "Q1"))
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1")
        #expect(library.source(of: "Q1") == .yours && library.definition(id: "Q1")?.edges == Self.edges)
        try library.restoreTiming(of: earlier, id: "Q1")
        #expect(library.source(of: "Q1") == .builtIn && library.definition(id: "Q1")?.edges == Self.edges)
        #expect(library.definition(id: "Q1")?.startFinish == Self.shipped.startFinish)
    }

    /// The same by hand: the shipped line and sectors chosen again.
    @Test func theShippedLineChosenAgainLeavesNoCopy() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(Self.shipped)
        try library.setTiming(line: Self.moved, id: "Q1")
        #expect(Self.hasFile(library) && library.source(of: "Q1") == .yours)
        #expect(library.definition(id: "Q1")?.startFinish == Self.moved)
        try library.setTiming(line: Self.shipped.startFinish, sectors: Self.shipped.sectors, id: "Q1")
        #expect(!Self.hasFile(library) && library.source(of: "Q1") == .builtIn)
    }

    @Test func whatWasKeptSinceStaysWhenTheLineIsPutBack() throws {
        let folders = try Folders()
        let library = folders.library
        try library.save(Self.shipped)
        let earlier = try #require(library.definition(id: "Q1"))
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1")
        // Since then: turns named, edges measured, a plan made.
        var since = try #require(library.definition(id: "Q1"))
        #expect(since.startFinish == Self.moved && since.sectors == Self.gates)
        since.turnNames = [TurnName(label: "4", latitude: 47.001, longitude: 11.002)]
        since.edges = Self.edges
        since.plan = Self.plan
        try library.save(since)
        try library.restoreTiming(of: earlier, id: "Q1")
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == earlier.startFinish && now.sectors == earlier.sectors)
        #expect(now.turnNames == since.turnNames && now.edges == Self.edges && now.plan == Self.plan)
    }

    /// Undo of one of the two leaves the other as it was set since.
    @Test func eitherGoesBackWithoutTheOther() throws {
        let folders = try Folders()
        let library = folders.library
        try library.setTiming(line: Self.moved, id: "Q1") { Self.fresh }
        let withLine = try #require(library.definition(id: "Q1"))
        try library.setTiming(sectors: Self.gates, id: "Q1")
        try library.restoreTiming(of: nil, id: "Q1", sectors: false)
        #expect(library.definition(id: "Q1")?.startFinish == nil)
        #expect(library.definition(id: "Q1")?.sectors == Self.gates)
        try library.setTiming(line: Self.shipped.startFinish, id: "Q1")
        try library.restoreTiming(of: withLine, id: "Q1", line: false)
        #expect(library.definition(id: "Q1")?.startFinish == Self.shipped.startFinish)
        #expect(library.definition(id: "Q1")?.sectors == SectorSpec())
    }

    @Test func aCircuitNothingWasKeptForIsMadeAndGoesAgain() throws {
        let folders = try Folders()
        let library = folders.library
        try library.setTiming(line: Self.moved, sectors: SectorSpec(), id: "Q1") { Self.fresh }
        #expect(library.definition(id: "Q1")?.startFinish == Self.moved)
        try library.restoreTiming(of: nil, id: "Q1")
        #expect(!Self.hasFile(library) && library.definition(id: "Q1") == nil)
        // With edges measured in between, only the line goes.
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1") { Self.fresh }
        try library.setEdges(Self.edges, id: "Q1")
        try library.restoreTiming(of: nil, id: "Q1")
        let left = try #require(library.definition(id: "Q1"))
        #expect(left.startFinish == nil && left.sectors == SectorSpec() && left.edges == Self.edges)
    }

    @Test func nothingIsWrittenForNoChange() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(Self.shipped)
        try library.setTiming(line: Self.shipped.startFinish, sectors: Self.shipped.sectors, id: "Q1")
        #expect(!Self.hasFile(library))
        // The driver's own, which is stamped each time it is written.
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1")
        var own = try #require(library.definition(id: "Q1"))
        own.modified = Date(timeIntervalSince1970: 1_000_000)
        try TrackLibrary.write(own, to: library.url(for: "Q1"))
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: "Q1")
        try library.setTiming(id: "Q1")
        #expect(library.definition(id: "Q1")?.modified == own.modified)
        try library.setTiming(line: Self.moved, id: "Q2")
        #expect(library.definition(id: "Q2") == nil, "there is no definition to put it on")
    }

    /// A definition made for the circuit may come with its line. It is written, as nothing is kept yet;
    /// one with neither a line nor sectors would say nothing.
    @Test func aNewDefinitionIsWrittenWhenItSaysSomething() throws {
        let folders = try Folders()
        let library = folders.library
        try library.setTiming(sectors: SectorSpec(), id: "Q1") { Self.fresh }
        #expect(!Self.hasFile(library))
        var withLine = Self.fresh
        withLine.startFinish = Self.moved
        try library.setTiming(line: Self.moved, sectors: SectorSpec(), id: "Q1") { withLine }
        #expect(library.definition(id: "Q1")?.startFinish == Self.moved)
        try library.remove(id: "Q1")
        try library.setTiming(sectors: Self.gates, id: "Q1") { Self.fresh }
        #expect(library.definition(id: "Q1")?.sectors == Self.gates, "sectors alone, for files with their own laps")
    }

    /// Most circuits ship with a line and nothing else. Each part is set alone, and neither takes the other
    /// off: a copy with no line would read as the shipped definition again.
    @Test func atACircuitShippedWithOnlyALineTheOtherPartStays() throws {
        let folders = try Folders()
        let library = folders.library
        var shipped = Self.shipped
        shipped.turnNames = []
        try folders.ship(shipped)
        try library.setTiming(sectors: Self.gates, id: "Q1")
        var now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == shipped.startFinish && now.sectors == Self.gates)
        #expect(library.source(of: "Q1") == .yours)
        try library.setTiming(line: Self.moved, id: "Q1")
        now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == Self.moved && now.sectors == Self.gates)
        // Equal sectors again, on the driver's line: still theirs.
        try library.setTiming(sectors: SectorSpec(), id: "Q1")
        now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == Self.moved && now.sectors == SectorSpec())
        #expect(library.source(of: "Q1") == .yours)
        try library.restoreTiming(of: shipped, id: "Q1")
        #expect(!Self.hasFile(library) && library.definition(id: "Q1")?.startFinish == shipped.startFinish)
    }

    @Test func aConfigurationsLineIsItsOwn() throws {
        let folders = try Folders()
        let library = folders.library
        try library.save(Self.shipped)
        let key = CircuitKey.make("Q1", configuration: "Club Course")
        try library.setTiming(line: Self.moved, sectors: Self.gates, id: key) {
            TrackDefinition(circuitID: "Q1", configuration: "Club Course", name: "Test", latitude: 47, longitude: 11)
        }
        #expect(library.definition(id: key)?.startFinish == Self.moved)
        #expect(library.definition(id: "Q1")?.startFinish == Self.shipped.startFinish)
    }
    /// Pinned in place of a list by position; the driver's own names stay, and so does everything else.
    @Test func turnsArePinnedOnlyWhereNoneAreNamed() throws {
        let folders = try Folders()
        let library = folders.library
        let pins = [TurnName(label: "3", latitude: 47, longitude: 11)]
        try library.pinTurns(pins, id: "Q1")
        #expect(library.definition(id: "Q1") == nil, "nothing to pin them on")
        try library.pinTurns(pins, id: "Q1") { Self.fresh }
        #expect(library.definition(id: "Q1")?.turnNames == pins)
        try library.restoreTurns(of: nil, id: "Q1")
        #expect(library.definition(id: "Q1") == nil)
        var listed = Self.fresh
        (listed.startFinish, listed.cornerLabels) = (Self.moved, ["Hairpin"])
        try library.save(listed)
        try library.pinTurns(pins, id: "Q1")
        let pinned = try #require(library.definition(id: "Q1"))
        #expect(pinned.turnNames == pins && pinned.cornerLabels.isEmpty && pinned.startFinish == Self.moved)
        try library.pinTurns([], id: "Q1")
        try library.pinTurns([TurnName(label: "4", latitude: 47, longitude: 11)], id: "Q1")
        #expect(library.definition(id: "Q1")?.turnNames == pins)
    }

    /// A change of several definitions of which the last cannot be written leaves the first as it was.
    @Test func aChangeOfSeveralIsWholeOrNotAtAll() throws {
        let folders = try Folders()
        let library = folders.library
        try library.save(Self.shipped)
        let club = CircuitKey.make("Q1", configuration: "Club Course")
        let before = library.definition(id: "Q1")
        #expect(throws: CocoaError.self) {
            try library.whole(["Q1", club]) {
                try library.setTiming(line: Self.moved, id: "Q1")
                try library.setTiming(line: Self.moved, id: club) {
                    TrackDefinition(
                        circuitID: "Q1", configuration: "Club Course", name: "Test", latitude: 47, longitude: 11)
                }
                throw CocoaError(.fileWriteUnknown)
            }
        }
        #expect(library.definition(id: "Q1")?.startFinish == before?.startFinish)
        #expect(library.definition(id: club) == nil)
        try library.whole(["Q1"]) { try library.setTiming(line: Self.moved, id: "Q1") }
        #expect(library.definition(id: "Q1")?.startFinish == Self.moved)
    }

    /// What a new file at the circuit is told it was given.
    @Test func aDefinitionSaysWhatOfItIsUsed() {
        var definition = TrackDefinition(circuitID: "Q1", name: "Test", latitude: 50, longitude: 6)
        definition.sectors = SectorSpec(mode: .equalDistance, count: 4)
        #expect(definition.setupWords == "sectors")
        definition.turnNames = [TurnName(label: "1", latitude: 50, longitude: 6)]
        #expect(definition.setupWords == "sectors and turn names")
        definition.sectors = SectorSpec()
        #expect(definition.setupWords == "turn names")
        definition.startFinish = LapLineSpec(latitude: 50, longitude: 6)
        #expect(definition.setupWords == "start/finish and sectors")
    }
}
