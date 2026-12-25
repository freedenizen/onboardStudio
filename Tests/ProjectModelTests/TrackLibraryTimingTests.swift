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
        try library.setTiming(line: Self.moved, sectors: SectorSpec(), id: "Q1")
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
        since.turnNames = [TurnName(label: "4", latitude: 47.001, longitude: 11.002)]
        since.edges = Self.edges
        since.plan = Self.plan
        try library.save(since)
        try library.restoreTiming(of: earlier, id: "Q1")
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == earlier.startFinish && now.sectors == earlier.sectors)
        #expect(now.turnNames == since.turnNames && now.edges == Self.edges && now.plan == Self.plan)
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
        try library.setTiming(line: nil, sectors: SectorSpec(), id: "Q2") { Self.fresh }
        try library.setTiming(line: Self.moved, sectors: SectorSpec(), id: "Q2")
        #expect(!Self.hasFile(library, "Q2"), "there is no definition to put it on")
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
}
