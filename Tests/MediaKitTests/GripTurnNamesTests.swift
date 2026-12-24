import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #907: the Grip row's corner sentence names the corners by the circuit's turns whichever way the
/// grip was read — at import, or again by itself after a change to how grip is measured — and a
/// change made in Name Turns… reaches the sentence of every session at the circuit.
@Suite("The Grip row names corners by the circuit's turns (#907)", .serialized)
struct GripTurnNamesTests {
    static let csv = TrackDayImportTests.fixtures.appending(path: ".circuit/coaching-laps-at-circuit.csv")

    let scratch = FileManager.default.temporaryDirectory.appending(path: "grip-turns-\(UUID().uuidString)")
    var logbook: Logbook { Logbook(directory: scratch.appending(path: "Logbook")) }
    var tracks: TrackLibrary { TrackLibrary(directory: scratch.appending(path: "Tracks")) }

    /// The circuit the fixture drives, with every corner it finds named `prefix`1, `prefix`2, …
    func definition(_ prefix: String) throws -> TrackDefinition {
        let session = try FormatDetector.importSession(at: Self.csv, options: SessionBuilder.Options())
        let circuit = try #require(CircuitCatalog.identify(session)).circuit
        let best = try #require(LapDeltas.sessionBest(in: session))
        let profile = try #require(LapProfile(lap: best, in: session))
        let corners = CornerDetector.corners(of: profile)
        try #require(!corners.isEmpty)
        let names = corners.enumerated().compactMap { TurnName(label: "\(prefix)\($0.offset + 1)", corner: $0.element) }
        return TrackDefinition(circuitID: circuit.id, name: circuit.name, latitude: 0, longitude: 0, turnNames: names)
    }

    func labels(_ entry: LogbookEntry?) -> [String] { entry?.grip?.bestLap?.corners.map(\.label) ?? [] }

    /// The fixture entered with the circuit's turns named `T…`.
    func entered() async throws -> LogbookEntry {
        try tracks.save(try definition("T"))
        _ = await TrackDayImport.run([Self.csv], into: logbook, tracks: tracks)
        let entry = try #require(logbook.entries().first)
        try #require(!labels(entry).isEmpty, "the fixture's best lap has corners to name")
        return entry
    }

    @Test func aGripReadAgainAfterAMeasurementChangeTakesTheCircuitsTurns() async throws {
        defer { try? FileManager.default.removeItem(at: scratch) }
        let entry = try await entered()
        #expect(labels(entry).allSatisfy { $0.hasPrefix("T") }, "at import: \(labels(entry))")
        #expect(!entry.gripNamesOtherTurns(than: LogbookReferences.definition(for: entry, in: tracks)))

        // As a build before #859 kept it, read with no circuit's turns: the corners numbered.
        var old = entry
        let plain = try #require(LogbookReferences.load(entry, mapping: AttributeMappingTable()))
        old.grip = GripRecord(session: plain).map { GripRecord(envelope: $0.envelope, bestLap: $0.bestLap) }
        old.gripMeasurement = 3
        try logbook.save(old)
        #expect(!labels(old).contains { $0.hasPrefix("T") }, "read without the turns: \(labels(old))")

        // Read again by itself, as the Logbook does after a reload, it takes the circuit's turns.
        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook, tracks: tracks).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(labels(read) == labels(entry))
        #expect(read.gripMeasurement == LogbookEntry.gripMeasurement && read.notes == entry.notes)
        #expect(!read.gripNamesOtherTurns(than: LogbookReferences.definition(for: read, in: tracks)))
    }

    @Test func turnsRenamedInNameTurnsReachTheSentence() async throws {
        defer { try? FileManager.default.removeItem(at: scratch) }
        let entry = try await entered()
        #expect(LogbookReferences.gripNamingOtherTurns(in: [entry], tracks: tracks).isEmpty)

        // Name Turns… renames every turn.
        let renamed = try definition("R")
        try tracks.save(renamed)
        let current = try #require(LogbookReferences.definition(for: entry, in: tracks))
        #expect(entry.gripNamesOtherTurns(than: current))
        #expect(LogbookReferences.gripNamingOtherTurns(in: [entry], tracks: tracks) == [entry.id: renamed.turnsKey])

        #expect(LogbookReferences.readFiguresAgain(of: [entry.id], in: logbook, tracks: tracks).isEmpty)
        let read = try #require(logbook.entry(id: entry.id))
        #expect(labels(read).count == labels(entry).count && labels(read).allSatisfy { $0.hasPrefix("R") })
        // Read once: nothing more to do until the turns change again.
        #expect(LogbookReferences.gripNamingOtherTurns(in: [read], tracks: tracks).isEmpty)
    }

    @Test func aGripWithNothingToNameOrNoCircuitTurnsIsLeft() async throws {
        defer { try? FileManager.default.removeItem(at: scratch) }
        let entry = try await entered()
        // Kept before the key was, at a circuit with no definition: named by no circuit's turns, as now.
        var unkeyed = entry
        unkeyed.grip?.turns = nil
        #expect(!unkeyed.gripNamesOtherTurns(than: nil))
        #expect(unkeyed.gripNamesOtherTurns(than: LogbookReferences.definition(for: entry, in: tracks)))
        // No corners in its best lap: no sentence to name.
        var cornerless = entry
        cornerless.grip?.bestLap?.corners = []
        #expect(!cornerless.gripNamesOtherTurns(than: try definition("R")))
        // Waiting for a reading anyway: that reading names it.
        var waiting = entry
        waiting.gripMeasurement = 3
        #expect(!waiting.gripNamesOtherTurns(than: try definition("R")))
    }
}
