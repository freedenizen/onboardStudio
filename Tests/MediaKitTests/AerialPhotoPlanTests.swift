import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #918: which circuits the logbook's sessions ask a photo of.
@Suite("Which circuits an aerial photo is fetched for (#918)")
struct AerialPhotoPlanTests {
    static let began = Date(timeIntervalSince1970: 1_781_395_200)

    static func circuit(_ name: String) throws -> Circuit {
        try #require(CircuitCatalog.search(name).first)
    }

    static func session(at id: String?, day: Double, configuration: String? = nil) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/\(day).csv", contentHash: "\(day)", byteCount: 1, importerID: "test"),
            circuitID: id, trackName: "Somewhere", added: began.addingTimeInterval(day * 86_400))
        entry.configuration = configuration
        return entry
    }

    static func record(_ circuit: Circuit, photo: Bool, through day: Double? = nil) throws -> AerialPhotoRecord {
        let box = try #require(GeoBox(west: -122.34, south: 39.53, east: -122.32, north: 39.55))
        var record = AerialPhotoRecord(
            circuit: circuit.id, asked: box, fetched: began,
            sessionsThrough: day.map { began.addingTimeInterval($0 * 86_400) })
        if photo { (record.picture, record.extent) = ("a.jpg", box) }
        return record
    }

    @Test func onlySessionsAddedSinceAtCircuitsWithPhotosAreAskedAbout() throws {
        let thunderhill = try Self.circuit("Thunderhill")
        let silverstone = try Self.circuit("Silverstone")
        let entries = [
            Self.session(at: thunderhill.id, day: 1), Self.session(at: thunderhill.id, day: 2),
            Self.session(at: thunderhill.id, day: 3, configuration: "West"), Self.session(at: silverstone.id, day: 4),
            Self.session(at: nil, day: 5), Self.session(at: "Q0-not-in-the-catalogue", day: 6),
        ]
        let due = AerialPhotoPlan.due(in: entries, since: Self.began, records: [:])
        // Not Silverstone, which the photos do not cover, nor a place named by hand.
        #expect(due.map(\.circuit) == [thunderhill])
        // The newest session of each configuration.
        #expect(due.first?.sessions.map(\.id) == [entries[2].id, entries[1].id])
        #expect(due.first?.through == entries[2].added)
        // The logbook from before is not swept, but can be asked about by hand.
        let later = Self.began.addingTimeInterval(10 * 86_400)
        #expect(AerialPhotoPlan.due(in: entries, since: later, records: [:]).isEmpty)
        #expect(AerialPhotoPlan.due(at: thunderhill, in: entries)?.sessions.count == 2)
        #expect(AerialPhotoPlan.due(at: silverstone, in: []) == nil)
    }

    @Test func aCircuitIsAskedAboutAgainForNewLapsOrAfter30DaysOfNone() throws {
        let circuit = try Self.circuit("Thunderhill")
        let entries = [Self.session(at: circuit.id, day: 1), Self.session(at: circuit.id, day: 2)]
        func due(_ record: AerialPhotoRecord, day: Double = 3) -> [LogbookEntry] {
            AerialPhotoPlan.due(
                in: entries, since: Self.began, records: [circuit.id: record],
                now: Self.began.addingTimeInterval(day * 86_400)
            ).flatMap(\.sessions)
        }
        #expect(due(try Self.record(circuit, photo: true, through: 2)).isEmpty)
        #expect(due(try Self.record(circuit, photo: true, through: 1)).map(\.id) == [entries[1].id])
        // A photo Replay fetched has been held against no session of the logbook yet.
        #expect(due(try Self.record(circuit, photo: true)).count == 1)
        #expect(due(try Self.record(circuit, photo: false, through: 1)).isEmpty)
        #expect(due(try Self.record(circuit, photo: false, through: 1), day: 31).count == 1)
    }

    @Test func aConfigurationsPhotoIsItsCircuits() throws {
        let circuit = try Self.circuit("Thunderhill")
        #expect(AerialPhotoPlan.circuit(forKey: CircuitKey.make(circuit.id, configuration: "West")) == circuit)
        #expect(AerialPhotoPlan.circuit(forKey: "") == nil && AerialPhotoPlan.circuit(forKey: "My Street") == nil)
    }
}
