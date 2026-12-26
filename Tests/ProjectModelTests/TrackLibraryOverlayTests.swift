import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// Edges and a plan are laid over a shipped definition, and never hide it (#918).
@Suite("What is kept over a shipped track definition (#918)")
struct TrackLibraryOverlayTests {
    typealias Folders = TrackLibraryBuiltInTests.Folders
    static let edges = TrackDefinitionEdgesTests.edges()
    static let plan = NextSessionPlan(experiments: [PlannedExperiment(cornerLabel: "3a", text: "Brake later.")])

    static func hasFile(_ library: TrackLibrary) -> Bool {
        FileManager.default.fileExists(atPath: library.url(for: "Q1").path)
    }

    /// The shipped definition as a later version of the app has it.
    static var corrected: TrackDefinition {
        var shipped = TrackLibraryBuiltInTests.shipped
        shipped.startFinish = LapLineSpec(latitude: 47.0005, longitude: 11, headingDegrees: 95)
        shipped.turnNames = [TurnName(label: "3b", latitude: 47.001, longitude: 11.002)]
        shipped.credit = "Somebody, CC0"
        return shipped
    }

    @Test func aCorrectionToTheShippedFileComesThroughUnderTheEdges() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try library.setEdges(Self.edges, id: "Q1")
        try library.remember(Self.plan, id: "Q1") { nil }
        #expect(library.source(of: "Q1") == .builtIn)
        try folders.ship(Self.corrected)
        for definition in [library.definition(id: "Q1"), library.all().first, library.configurations(of: "Q1").first] {
            let now = try #require(definition)
            #expect(now.startFinish == Self.corrected.startFinish && now.turnNames == Self.corrected.turnNames)
            #expect(now.edges == Self.edges && now.plan == Self.plan && now.credit == "Somebody, CC0")
        }
        #expect(library.all().count == 1)
    }

    @Test func whatIsWrittenIsOnlyWhatIsKept() throws {
        let folders = try Folders()
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try folders.library.setEdges(Self.edges, id: "Q1")
        let file = try TrackLibrary.read(from: folders.library.url(for: "Q1"))
        #expect(!file.hasGeometry && file.edges == Self.edges && file.id == "Q1")
    }

    @Test func anOverlayThatHoldsNothingGoes() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try library.setEdges(Self.edges, id: "Q1")
        try library.remember(Self.plan, id: "Q1") { nil }
        try library.setEdges(nil, id: "Q1")
        #expect(library.definition(id: "Q1")?.plan == Self.plan && Self.hasFile(library))
        try library.forgetPlan(id: "Q1")
        #expect(!Self.hasFile(library) && library.source(of: "Q1") == .builtIn)
    }

    /// Naming turns or saving a line is the driver's own from then on, as it always was, with the edges on it.
    @Test func anEditOfTheCircuitMakesTheDriversOwn() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try library.setEdges(Self.edges, id: "Q1")
        var setup = try #require(library.definition(id: "Q1"))
        setup.turnNames = [TurnName(label: "4", latitude: 47.001, longitude: 11.002)]
        setup.edges = nil
        try library.saveSetup(setup)
        try folders.ship(Self.corrected)
        let own = try #require(library.definition(id: "Q1"))
        #expect(library.source(of: "Q1") == .yours && own.turnNames.map(\.label) == ["4"])
        #expect(own.edges == Self.edges && own.startFinish == TrackLibraryBuiltInTests.shipped.startFinish)
        // Edges put right after that are still the driver's own definition's.
        try library.setEdges(nil, id: "Q1")
        #expect(library.source(of: "Q1") == .yours && library.definition(id: "Q1")?.edges == nil)
    }

    /// Undo of Name Turns at a shipped circuit leaves no copy of it behind.
    @Test func namingTurnsAndUndoingItIsTheShippedDefinitionAgain() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try library.setEdges(Self.edges, id: "Q1")
        let earlier = try #require(library.definition(id: "Q1"))
        var named = earlier
        named.turnNames = [TurnName(label: "4", latitude: 47.001, longitude: 11.002)]
        try library.save(named)
        #expect(library.source(of: "Q1") == .yours)
        try library.restoreTurns(of: earlier, id: "Q1")
        #expect(library.source(of: "Q1") == .builtIn && library.definition(id: "Q1")?.edges == Self.edges)
    }

    @Test func anExportedCircuitIsTheWholeOfIt() throws {
        let folders = try Folders()
        let library = folders.library
        try folders.ship(Self.corrected)
        try library.setEdges(Self.edges, id: "Q1")
        let setup = try #require(library.definition(id: "Q1"))
        let shared = library.forSharing(setup)
        #expect(shared.edges == Self.edges && shared.turnNames == Self.corrected.turnNames)
        #expect(shared.startFinish == Self.corrected.startFinish && shared.credit == "Somebody, CC0")
    }

    /// Exported from the Logbook it is the definition as it is kept, plan and all (#934).
    @Test func thePlanStaysWithTheDriver() throws {
        let library = try Folders().library
        var kept = Self.corrected
        kept.plan = NextSessionPlan(experiments: [], fromLap: 3)
        try library.save(kept)
        kept = try #require(library.definition(id: kept.id))
        #expect(kept.plan != nil && library.forSharing(kept).plan == nil && kept.isWorthSharing)
        var planOnly = TrackDefinition(circuitID: "Q2", name: "Spa", latitude: 50, longitude: 6)
        planOnly.plan = kept.plan
        #expect(!planOnly.isWorthSharing)
    }

    /// Edges from someone else are laid over the shipped definition with whose they are, and the shipped one's own credit
    /// and its corrections still come through (#934).
    @Test func whoseTheEdgesAreIsLaidOverTheShippedCredit() throws {
        let folders = try Folders()
        let library = folders.library
        var shipped = TrackLibraryBuiltInTests.shipped
        shipped.credit = "LapViz, MIT"
        try folders.ship(shipped)
        var given = shipped
        (given.edges, given.credit) = (Self.edges, "Someone")
        try library.take(given, turns: false, edges: true, id: "Q1")
        #expect(library.definition(id: "Q1")?.credit == "LapViz, MIT", "what stays is owed to whom it was")
        try library.addCredit(given.credit, id: "Q1")
        try library.addCredit(given.credit, id: "Q1")
        #expect(library.definition(id: "Q1")?.credit == "LapViz, MIT; Someone")
        #expect(library.source(of: "Q1") == .builtIn)
        #expect(library.forSharing(shipped).credit == "LapViz, MIT; Someone")
        try folders.ship(Self.corrected)
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.startFinish == Self.corrected.startFinish && now.credit == "Somebody, CC0; Someone")
        try library.takeBackCredit("Someone; Somebody, CC0", to: Self.corrected, id: "Q1")
        #expect(library.definition(id: "Q1")?.credit == "Somebody, CC0" && library.source(of: "Q1") == .builtIn)
        try library.setEdges(nil, id: "Q1")
        #expect(!Self.hasFile(library))
    }

    @Test func bothAreNamedOnce() {
        #expect(TrackCredit.joined(nil, nil) == nil && TrackCredit.joined("A", nil) == "A")
        #expect(TrackCredit.joined("A", " ") == "A" && TrackCredit.joined(nil, "B") == "B")
        #expect(TrackCredit.joined("A; B", "B; C") == "A; B; C" && TrackCredit.joined("A;B", "B") == "A;B")
        #expect(TrackCredit.joined("A", "B; B") == "A; B")
        #expect(TrackCredit.areSame("A; B", "B;A") && !TrackCredit.areSame("A; B", "A") && TrackCredit.areSame(nil, ""))
        #expect(TrackCredit.leaving(out: "A", of: "A; B") == "B" && TrackCredit.leaving(out: "A", of: "A") == nil)
    }

    /// A shipped file may have edges. The driver's go over them, and theirs removed is a decision against it.
    @Test func shippedEdgesAreReplacedAndCanBeRemoved() throws {
        let folders = try Folders()
        let library = folders.library
        var shipped = TrackLibraryBuiltInTests.shipped
        shipped.edges = Self.edges
        try folders.ship(shipped)
        var moved = Self.edges
        moved.adjustedByHand = true
        try library.setEdges(moved, id: "Q1")
        #expect(library.definition(id: "Q1")?.edges == moved && library.source(of: "Q1") == .builtIn)
        // Put back as they were shipped, there is nothing to keep.
        try library.setEdges(Self.edges, id: "Q1")
        #expect(!Self.hasFile(library))
        try library.setEdges(nil, id: "Q1")
        #expect(library.definition(id: "Q1")?.edges == nil && library.source(of: "Q1") == .yours)
    }
}
