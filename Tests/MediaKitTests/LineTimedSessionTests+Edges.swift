import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

extension LineTimedSessionTests {
    /// Refused for good, the edges would not be measured once the line is put back.
    @Test func edgesAreNotRefusedForLapsNoLineTimes() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try await added()
        let sessions = try #require(EdgeMeasurementPlan.sessions(at: LogbookFilter.circuitKey(of: entry), in: [entry]))
        let circuit = try #require(CircuitCatalog.identify(try file())).circuit
        let due = EdgeMeasurementPlan.Due(key: circuit.id, circuit: circuit, sessions: sessions, picture: "a.jpg")
        func reading() -> EdgeMeasurement.Reading {
            EdgeMeasurement.Laps.read(sessions) { LogbookReferences.load($0, through: mappings, tracks: tracks) }
        }
        func source(_ entry: LogbookEntry) -> EdgeNote.LapsSource? {
            LogbookReferences.lapsSources(of: [entry], through: mappings, tracks: tracks)[entry.id]
        }
        func isDue(_ note: EdgeNote) throws -> Bool {
            let photo = try #require(try EdgeMeasurementPlanTests.photo().values.first)
            let dues = EdgeMeasurementPlan.due(
                in: [entry], photos: [circuit.id: photo], notes: [due.key: note], source: source
            ) { _ in false }
            return !dues.isEmpty
        }
        let timed = try #require(due.note(of: .unclear, from: reading()))
        #expect(try timed.missing.isEmpty && !isDue(timed))
        try change(.moved)
        #expect(try !isDue(timed), "it was measured with its laps")
        let without = reading()
        #expect(without.isWhole && !without.hasAllLaps)
        #expect(due.note(of: .noLap, from: without) == nil, "nobody knows with which lines")
        let tried = LogbookReferences.lapsSources(of: sessions.all, through: mappings, tracks: tracks)
        #expect(try #require(tried[entry.id]) == source(entry))
        let note = try #require(due.note(of: .noLap, from: without, tried: tried, source: source))
        // Not at each launch (#992), and once the line is put back.
        #expect(try note.missing.map(\.session) == [entry.id] && !isDue(note))
        try change(.kept)
        #expect(try isDue(note) && reading().hasAllLaps)
        // Its file away there is nothing to try.
        try FileManager.default.removeItem(at: #require(entry.resolveFile()))
        #expect(source(entry) == nil)
        #expect(try !isDue(note))
    }
}
