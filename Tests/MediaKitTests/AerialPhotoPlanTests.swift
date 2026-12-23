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
        let zandvoort = try Self.circuit("Zandvoort")
        let entries = [
            Self.session(at: thunderhill.id, day: 1), Self.session(at: thunderhill.id, day: 2),
            Self.session(at: thunderhill.id, day: 3, configuration: "West"), Self.session(at: silverstone.id, day: 4),
            Self.session(at: nil, day: 5), Self.session(at: "Q0-not-in-the-catalogue", day: 6),
            Self.session(at: zandvoort.id, day: 2.5),
        ]
        let due = AerialPhotoPlan.due(in: entries, since: Self.began, records: [:])
        // Not Silverstone, as nobody has open photos there, nor a place named by hand.
        #expect(due.map(\.circuit) == [thunderhill, zandvoort])
        // The sessions of each configuration, the newest first.
        #expect(due.first?.sessions.map { $0.map(\.id) } == [[entries[1].id, entries[0].id], [entries[2].id]])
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
            ).flatMap(\.sessions).flatMap(\.self)
        }
        #expect(due(try Self.record(circuit, photo: true, through: 2)).isEmpty)
        #expect(due(try Self.record(circuit, photo: true, through: 1)).map(\.id) == [entries[1].id])
        // A photo Replay fetched has been held against no session of the logbook yet.
        #expect(due(try Self.record(circuit, photo: true)).count == 2)
        #expect(due(try Self.record(circuit, photo: false, through: 1)).isEmpty)
        #expect(due(try Self.record(circuit, photo: false, through: 1), day: 31).count == 2)
    }

    @Test func aConfigurationsPhotoIsItsCircuits() throws {
        let circuit = try Self.circuit("Thunderhill")
        #expect(AerialPhotoPlan.circuit(forKey: CircuitKey.make(circuit.id, configuration: "West")) == circuit)
        #expect(AerialPhotoPlan.circuit(forKey: "") == nil && AerialPhotoPlan.circuit(forKey: "My Street") == nil)
    }

    /// #942: each source's "none there" holds for 30 days by itself, and one never asked is asked at once.
    @Test func eachSourceIsAskedAgainInItsOwnTime() throws {
        let circuit = try Self.circuit("Hockenheimring")
        let all = AerialPhotoPlan.sources(at: circuit, record: nil).map(\.id)
        try #require(all.count >= 2)
        var record = try Self.record(circuit, photo: false)
        (record.source, record.othersWithNone) = (all[0], [all[1]: Self.began.addingTimeInterval(-20 * 86_400)])
        func asked(_ day: Double, byHand: Bool = false) -> [String] {
            let now = Self.began.addingTimeInterval(day * 86_400)
            return AerialPhotoPlan.sources(at: circuit, record: record, byHand: byHand, now: now).map(\.id)
        }
        #expect(asked(1) == Array(all.dropFirst(2)))
        #expect(asked(11) == Array(all.dropFirst(1)))
        #expect(asked(31) == all)
        #expect(asked(1, byHand: true) == all, "the button asks everybody")
        // A photo that is there is widened from where it came, if that can be.
        var kept = try Self.record(circuit, photo: true)
        kept.source = all[1]
        #expect(AerialPhotoPlan.sources(at: circuit, record: kept).map(\.id).prefix(2) == [all[1], all[0]])
    }

    /// #942: one that did not answer is not one that has none.
    @Test func whoDidNotAnswerIsNotSaidToHaveNone() throws {
        let circuit = try Self.circuit("Hockenheimring")
        let all = AerialPhotoPlan.sources(at: circuit, record: nil)
        try #require(all.count >= 2)
        let names = all.map(\.publisher)
        var record = try Self.record(circuit, photo: false)
        record.noteNoPhoto(from: [all[0].id], failed: [all[1].id], at: Self.began, after: nil)
        #expect(
            AerialPhotoPlan.line(for: circuit, record: record) == "No aerial photo yet: the \(names[1]) did not answer")
        #expect(
            AerialPhotoPlan.whyNoPhoto(of: circuit, record: record)
                == "The \(names[0]) had no photo of this circuit when it was last asked. The \(names[1]) did not "
                + "answer, and may have one.")
        let next = AerialPhotoPlan.sources(at: circuit, record: record, now: Self.began.addingTimeInterval(60))
        #expect(next.contains(all[1]) && !next.contains(all[0]), "asked again at once and not after 30 days")

        // Everybody has answered since.
        let blank = all.dropFirst().map(\.id)
        record.noteNoPhoto(from: blank, failed: [], at: Self.began.addingTimeInterval(90), after: record)
        #expect(AerialPhotoPlan.line(for: circuit, record: record) == "No aerial photo for this area")
        let why = AerialPhotoPlan.whyNoPhoto(of: circuit, record: record)
        #expect(names.allSatisfy(why.contains))
        #expect(why.hasSuffix("when they were last asked, so there is nothing to measure the edges on."))

        // It said lately that it has none: that it does not answer today changes nothing.
        let day = Self.began.addingTimeInterval(86_400)
        record.noteNoPhoto(from: [all[0].id], failed: [all[1].id], at: day, after: record)
        #expect(record.unanswered == nil && record.hadNone(all[1]))
        #expect(AerialPhotoPlan.whyNoPhoto(of: circuit, record: nil).hasPrefix("A circuit's edges are measured on"))
    }

    /// #942: a photo of a part of the place is asked about again when somebody did not answer, a day later.
    @Test func theRestOfAPhotoIsAskedForAgainTheNextDay() throws {
        let circuit = try Self.circuit("Hockenheimring")
        let all = AerialPhotoPlan.sources(at: circuit, record: nil)
        try #require(all.count >= 2)
        let entries = [Self.session(at: circuit.id, day: 0.1)]
        var record = try Self.record(circuit, photo: true, through: 1)
        record.source = all[1].id
        func due(_ hours: Double) -> Int {
            AerialPhotoPlan.due(
                in: entries, since: Self.began, records: [circuit.id: record],
                now: Self.began.addingTimeInterval(hours * 3_600)
            ).count
        }
        #expect(due(48) == 0, "a photo nobody is missing from is left alone")
        record.noteUnanswered([all[0].id], at: Self.began)
        #expect(due(23) == 0 && due(24) == 1)
        #expect(
            AerialPhotoPlan.sourcesForTheRest(at: circuit, record: record, now: Self.began.addingTimeInterval(86_400))
                == [all[0]])
        #expect(AerialPhotoPlan.line(for: circuit, record: record) == "Aerial photo: \(record.credit)")
    }

    @Test func theCardSaysWhosePhotoItIsOrThatThereIsNoneToHave() throws {
        let thunderhill = try Self.circuit("Thunderhill")
        #expect(AerialPhotoPlan.line(for: thunderhill, record: nil) == nil)
        let none = try Self.record(thunderhill, photo: false)
        #expect(AerialPhotoPlan.line(for: thunderhill, record: none) == "No aerial photo for this area")
        var kept = try Self.record(thunderhill, photo: true)
        kept.year = 2022
        #expect(AerialPhotoPlan.line(for: thunderhill, record: kept) == "Aerial photo: USGS NAIP, 2022")
        let silverstone = try Self.circuit("Silverstone")
        #expect(
            AerialPhotoPlan.line(for: silverstone, record: nil)
                == "No open aerial photos for this country (United Kingdom)")
        // One kept before is still shown, wherever it is.
        #expect(
            AerialPhotoPlan.line(for: silverstone, record: try Self.record(silverstone, photo: true))
                == "Aerial photo: USGS NAIP")
    }
}
