import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// The circuit's edges in its definition (#918). Every position is invented.
@Suite("Track edges in a definition (#918)")
struct TrackDefinitionEdgesTests {
    static func edges(_ detail: String = "Test 2026", points: Int = 3) -> TrackEdges {
        func side(_ longitude: Double) -> [GeoPoint] {
            (0..<points).map { GeoPoint(latitude: 47 + Double($0) * 1e-4, longitude: longitude) }
        }
        return TrackEdges(
            left: side(11), right: side(11.0002) + [GeoPoint(latitude: 47, longitude: 11.0003)],
            source: .init(kind: .aerialPhoto, detail: detail),
            uncertain: [.init(side: .right, first: 3, last: 1)], adjustedByHand: true,
            measured: Date(timeIntervalSince1970: 1_700_000_000))
    }

    static func definition(edges: TrackEdges? = nil) -> TrackDefinition {
        TrackDefinition(
            circuitID: "Q1", name: "Test Raceway", latitude: 47, longitude: 11,
            startFinish: LapLineSpec(latitude: 47, longitude: 11, headingDegrees: 90), edges: edges)
    }

    static let plan = NextSessionPlan(experiments: [PlannedExperiment(cornerLabel: "3a", text: "Brake later.")])

    /// The definition as a file with `json` for its edges is read.
    static func read(edges json: String) throws -> TrackDefinition {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrackDefinition.self, from: Data(#"{"name":"Test","edges":\#(json)}"#.utf8))
    }

    static let sound = #"[{"latitude":47,"longitude":11},{"latitude":47.0001,"longitude":11}]"#

    // MARK: - The file

    @Test func edgesRoundTripThroughAFile() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        let definition = Self.definition(edges: Self.edges())
        try folders.ship(definition)
        let read = try #require(folders.library.definition(id: "Q1"))
        #expect(read.edges == definition.edges)
    }

    @Test func coordinatesAreWrittenToACentimetre() throws {
        var edges = Self.edges()
        edges.left[0].latitude = 47.123456789012
        let data = try JSONEncoder().encode(edges)
        let written = try #require(String(bytes: data, encoding: .utf8))
        #expect(written.contains("47.1234568") && !written.contains("47.12345678"))
        // What is in memory after `sanitised` is what the file has.
        #expect(try JSONDecoder().decode(TrackEdges.self, from: data) == edges.sanitised())
    }

    @Test func aFileSavedBeforeHasNone() throws {
        #expect(try JSONDecoder().decode(TrackDefinition.self, from: Data(#"{"name":"Old"}"#.utf8)).edges == nil)
        #expect(try Self.read(edges: "null").edges == nil)
    }

    @Test(arguments: [
        #"{"left":[],"right":[]}"#,
        #"{"left":[{"latitude":47,"longitude":11}],"right":SOUND}"#,
        #"{"right":SOUND}"#,
        #"{"left":SOUND,"right":[{"latitude":147,"longitude":11},{"latitude":47,"longitude":11}]}"#,
        #"{"left":SOUND,"right":[{"latitude":47,"longitude":-181},{"latitude":47,"longitude":11}]}"#,
        #"{"left":SOUND,"right":[{"latitude":1e999,"longitude":11},{"latitude":47,"longitude":11}]}"#,
        #"{"left":SOUND,"right":[{"latitude":"x","longitude":11},{"latitude":47,"longitude":11}]}"#,
        #"{"left":SOUND,"right":[{"longitude":11},{"longitude":11}]}"#,
        #"{"left":SOUND,"right":7}"#, "[]", "7", #""edges""#, "{}",
    ])
    func damagedEdgesAreNoEdges(json: String) throws {
        let definition = try Self.read(edges: json.replacingOccurrences(of: "SOUND", with: Self.sound))
        #expect(definition.edges == nil)
        #expect(definition.name == "Test", "and the rest of the file is read")
    }

    @Test func oneSideMayBeUnknown() throws {
        let edges = try #require(try Self.read(edges: #"{"left":[],"right":\#(Self.sound)}"#).edges)
        #expect(edges.left.isEmpty && !edges.right.isEmpty)
        #expect(try JSONDecoder().decode(TrackEdges.self, from: JSONEncoder().encode(edges)).left.isEmpty)
    }

    @Test func tooManyPointsAreNoEdges() throws {
        let point = #"{"latitude":47,"longitude":11}"#
        func side(_ count: Int) -> String {
            "[" + [String](repeating: point, count: count).joined(separator: ",") + "]"
        }
        let most = TrackEdges.maximumPoints
        #expect(try Self.read(edges: #"{"left":\#(side(most)),"right":\#(Self.sound)}"#).edges?.left.count == most)
        #expect(try Self.read(edges: #"{"left":\#(side(most + 1)),"right":\#(Self.sound)}"#).edges == nil)
    }

    @Test func placesThatAreNoNumberAreNotSound() {
        var edges = Self.edges()
        #expect(edges.sanitised() != nil)
        for bad in [Double.nan, .infinity, -.infinity, 1e300] {
            edges.left[1].longitude = bad
            #expect(edges.sanitised() == nil)
        }
    }

    @Test func aSourceFromALaterBuildIsReadAndKept() throws {
        let edges = try #require(
            try Self.read(
                edges: #"{"left":\#(Self.sound),"right":\#(Self.sound),"source":{"kind":"lidar","detail":"2031"}}"#
            ).edges)
        #expect(edges.source == .init(kind: .init(rawValue: "lidar"), detail: "2031"))
        #expect(try JSONDecoder().decode(TrackEdges.self, from: JSONEncoder().encode(edges)).source == edges.source)
    }

    @Test func whatOnlyDescribesTheEdgesCanBeMissingOrDamaged() throws {
        let bare = try #require(try Self.read(edges: #"{"left":\#(Self.sound),"right":\#(Self.sound)}"#).edges)
        #expect(bare.uncertain.isEmpty && !bare.adjustedByHand)
        let damaged = #""source":3,"measured":"yesterday","uncertain":[{"side":"top","first":0,"last":1}]"#
        #expect(try Self.read(edges: #"{"left":\#(Self.sound),"right":\#(Self.sound),\#(damaged)}"#).edges != nil)
        // A stretch of points that are not there is left out; one across the loop's seam is kept.
        var edges = Self.edges()
        edges.uncertain.append(.init(side: .left, first: 0, last: 3))
        edges.uncertain.append(.init(side: .left, first: -1, last: 1))
        #expect(edges.sanitised()?.uncertain == [.init(side: .right, first: 3, last: 1)])
    }

    @Test func edgesAloneAreNoReasonToApplyADefinition() {
        #expect(!TrackDefinition(name: "Test", latitude: 47, longitude: 11, edges: Self.edges()).hasGeometry)
    }

    // MARK: - Who writes the definition

    @Test func savingAProjectsSettingsKeepsWhatTheProjectDoesNotHave() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        var kept = Self.definition(edges: Self.edges())
        kept.credit = "Somebody, MIT"
        kept.plan = Self.plan
        try folders.library.save(kept)
        var setup = Self.definition()
        setup.sectors = SectorSpec(mode: .equalDistance, count: 5)
        setup.startFinish = nil
        try folders.library.saveSetup(setup)
        let now = try #require(folders.library.definition(id: "Q1"))
        #expect(now.edges == Self.edges() && now.plan == Self.plan && now.credit == "Somebody, MIT")
        #expect(now.sectors.count == 5 && now.startFinish == nil, "what the project has is the project's")
    }

    @Test func savingOverAShippedDefinitionKeepsItsEdges() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        try folders.ship(Self.definition(edges: Self.edges()))
        try folders.library.saveSetup(Self.definition())
        #expect(folders.library.source(of: "Q1") == .yours)
        #expect(folders.library.definition(id: "Q1")?.edges == Self.edges())
    }

    @Test func edgesBelongToOneConfiguration() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        try folders.library.save(Self.definition(edges: Self.edges()))
        var club = Self.definition()
        club.configuration = "Club"
        try folders.library.saveSetup(club)
        #expect(folders.library.definition(id: club.id)?.edges == nil)
        #expect(folders.library.definition(id: "Q1")?.edges == Self.edges())
    }

    @Test func anImportReplacesTheEdgesOnlyWhenItHasSome() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        var kept = Self.definition(edges: Self.edges("Mine"))
        kept.plan = Self.plan
        try folders.library.save(kept)
        var received = Self.definition()
        received.credit = "Somebody, MIT"
        received.sectors = SectorSpec(mode: .equalDistance, count: 4)
        try folders.library.saveImported(received)
        var now = try #require(folders.library.definition(id: "Q1"))
        #expect(now.edges == Self.edges("Mine") && now.plan == Self.plan)
        #expect(now.credit == "Somebody, MIT" && now.sectors.count == 4)
        received.edges = Self.edges("Theirs")
        received.plan = NextSessionPlan(experiments: [PlannedExperiment(cornerLabel: "1", text: "Not mine.")])
        try folders.library.saveImported(received)
        now = try #require(folders.library.definition(id: "Q1"))
        #expect(now.edges == Self.edges("Theirs"))
        #expect(now.plan == Self.plan, "the plan here is the driver's own")
    }

    @Test func aFileToHandOnHasTheEdgesAndNotThePlan() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        var kept = Self.definition(edges: Self.edges())
        kept.plan = Self.plan
        kept.credit = "Somebody, MIT"
        try folders.library.save(kept)
        let shared = folders.library.forSharing(Self.definition())
        #expect(shared.edges == Self.edges() && shared.credit == "Somebody, MIT" && shared.plan == nil)
        #expect(shared.startFinish == kept.startFinish)
    }

    @Test func aPlanLeavesTheEdges() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        try folders.library.save(Self.definition(edges: Self.edges()))
        try folders.library.remember(Self.plan, id: "Q1") { nil }
        #expect(folders.library.definition(id: "Q1")?.edges == Self.edges())
        try folders.library.forgetPlan(id: "Q1")
        #expect(folders.library.definition(id: "Q1")?.edges == Self.edges())
    }

    /// Undo of Name Turns puts back the turns and nothing else: edges measured and a plan made since stay.
    @Test func undoingTheTurnsLeavesWhatCameAfter() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        let library = folders.library
        var earlier = Self.definition()
        earlier.cornerLabels = ["1", "2"]
        try library.save(earlier)
        var named = earlier
        named.cornerLabels = []
        named.turnNames = TrackLibraryBuiltInTests.shipped.turnNames
        named.turnsSetByHand = true
        try library.save(named)
        try library.setEdges(Self.edges(), id: "Q1")
        try library.remember(Self.plan, id: "Q1") { nil }
        try library.restoreTurns(of: earlier, id: "Q1")
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.turnNames.isEmpty && !now.turnsSetByHand && now.cornerLabels == ["1", "2"])
        #expect(now.edges == Self.edges() && now.plan == Self.plan && now.startFinish == earlier.startFinish)
    }

    @Test func undoingTheFirstThingKeptOfACircuitTakesItAway() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        let library = folders.library
        let bare = TrackDefinition(
            circuitID: "Q1", name: "Test", latitude: 47, longitude: 11,
            turnNames: TrackLibraryBuiltInTests.shipped.turnNames)
        try library.save(bare)
        try library.restoreTurns(of: nil, id: "Q1")
        #expect(library.source(of: "Q1") == nil)
        // Not once it has edges.
        try library.save(bare)
        try library.setEdges(Self.edges(), id: "Q1")
        try library.restoreTurns(of: nil, id: "Q1")
        let now = try #require(library.definition(id: "Q1"))
        #expect(now.turnNames.isEmpty && now.edges == Self.edges())
    }

    @Test func edgesAreSetAndClearedOnTheirOwn() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        let library = folders.library
        // Nothing to clear, and nothing to put them on.
        try library.setEdges(nil, id: "Q1") { Self.definition() }
        try library.setEdges(Self.edges(), id: "Q1")
        #expect(library.source(of: "Q1") == nil)
        // The first thing known of a circuit.
        try library.setEdges(Self.edges(), id: "Q1") { Self.definition() }
        #expect(library.definition(id: "Q1")?.edges == Self.edges())
        try library.remove(id: "Q1")
        // A shipped definition is where the driver's copy starts, and is not written.
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        try library.setEdges(Self.edges(), id: "Q1")
        #expect(library.definition(id: "Q1")?.edges == Self.edges())
        #expect(library.definition(id: "Q1")?.turnNames == TrackLibraryBuiltInTests.shipped.turnNames)
        try library.setEdges(nil, id: "Q1")
        let cleared = try #require(library.definition(id: "Q1"))
        #expect(library.source(of: "Q1") == .yours && cleared.edges == nil && !cleared.turnNames.isEmpty)
        // Edges that are not sound change nothing.
        var broken = Self.edges()
        broken.left = [broken.left[0]]
        #expect(throws: CocoaError.self) { try library.setEdges(broken, id: "Q1") }
        #expect(library.definition(id: "Q1")?.edges == nil)
    }
}
