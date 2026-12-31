import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: when a circuit's edges may be measured on a company's satellite picture, whom that asks, and what is said.
@Suite("When a satellite picture may be asked for (#942)")
struct AerialPhotoPlanMeasuringTests {
    typealias Plan = AerialPhotoPlan
    static let mapbox = AerialPhotoSource.mapbox
    static let mapTiler = AerialPhotoSource.mapTiler
    static let both = Plan.Keys(entered: [mapbox.id, mapTiler.id])
    static let now = Date(timeIntervalSince1970: 1_781_395_200)

    /// In a country with no open photos, in the US, in Denmark, whose photos want a key, and in two states' boxes.
    static func circuit(_ country: String) throws -> Circuit {
        let places = [
            "GB": (54.456, -5.469), "US": (39.54, -122.33), "DK": (56.3, 10.68), "DE": (49.469, 7.141), "": (0, 0),
        ]
        let place = try #require(places[country])
        return Circuit(id: "Q1", name: "Test", latitude: place.0, longitude: place.1, country: country)
    }

    static func record(
        none: [AerialPhotoSource], failed: [AerialPhotoSource] = [], daysAgo: Double = 1
    ) throws -> AerialPhotoRecord {
        let date = now.addingTimeInterval(-daysAgo * 86_400)
        var record = AerialPhotoRecord(circuit: "Q1", asked: AerialPhotoTilesFetchTests.box, fetched: date)
        record.noteNoPhoto(from: none.map(\.id), failed: failed.map(\.id), at: date, after: nil)
        return record
    }

    static func sources(_ circuit: Circuit, _ record: AerialPhotoRecord?, _ keys: Plan.Keys = both) -> [String] {
        Plan.measuringSources(at: circuit, record: record, keys: keys, now: now).map(\.place)
    }

    @Test func onlyWhereNothingOpenIsToBeHad() throws {
        let british = try Self.circuit("GB")
        #expect(Self.sources(british, nil) == ["Mapbox", "MapTiler"], "in the order Settings lists them")
        #expect(Self.sources(british, nil, .init(entered: [Self.mapTiler.id])) == ["MapTiler"])
        #expect(Self.sources(british, nil, .none).isEmpty)

        // Whoever covers the circuit is asked first, and must have said that there is none.
        let american = try Self.circuit("US")
        #expect(Self.sources(american, nil).isEmpty, "nobody has asked yet")
        #expect(Self.sources(american, try Self.record(none: [.usgs])) == ["Mapbox", "MapTiler"])
        #expect(Self.sources(american, try Self.record(none: [.usgs], daysAgo: 31)).isEmpty, "to be asked again first")

        // All of them: one that did not answer may have one.
        let german = try Self.circuit("DE")
        let states = AerialPhotoSource.covering(german)
        try #require(states.count == 2)
        #expect(Self.sources(german, try Self.record(none: [states[0]])).isEmpty)
        #expect(Self.sources(german, try Self.record(none: [states[0]], failed: [states[1]])).isEmpty)
        #expect(Self.sources(german, try Self.record(none: states)).count == 2)

        // One that wants a key too, whether there is one or not.
        let danish = try Self.circuit("DK")
        #expect(Self.sources(danish, nil).isEmpty)
        #expect(Plan.keyWanted(at: danish, record: nil, keys: Self.both)?.source == .denmark)
        #expect(Self.sources(danish, try Self.record(none: [.denmark])).count == 2)
    }

    /// Never to replace a photo there is, whoever's it is and however little it shows.
    @Test func notWhereThereIsAPhoto() throws {
        var record = AerialPhotoRecord(
            circuit: "Q1", asked: AerialPhotoTilesFetchTests.box, source: "A later build's", fetched: Self.now)
        (record.picture, record.extent) = ("q1.jpg", AerialPhotoTilesFetchTests.box)
        for country in ["GB", "US"] {
            let circuit = try Self.circuit(country)
            #expect(Self.sources(circuit, record).isEmpty)
            #expect(Plan.measuringLine(for: circuit, record: record, keys: Self.both, now: Self.now) == nil)
            #expect(Plan.measuringKeyWanted(at: circuit, record: record, keys: .none, now: Self.now) == nil)
        }
    }

    /// They are asked by a button and never by themselves: nothing of the logbook's is due for them.
    @Test func neverByThemselves() throws {
        let british = try #require(CircuitCatalog.circuit(id: "Q6415707"))
        let entries = [AerialPhotoPlanTests.session(at: british.id, day: 3)]
        #expect(Plan.due(in: entries, since: AerialPhotoPlanTests.began, records: [:], keys: Self.both).isEmpty)
        #expect(Plan.askable(at: british, keys: Self.both, byHand: true).isEmpty)
        #expect(Plan.sources(at: british, record: nil, keys: Self.both, byHand: true).isEmpty)
    }

    // MARK: - What is said

    @Test func theCardSaysThatNoPhotoIsKept() throws {
        let circuit = try Self.circuit("GB")
        func line(_ keys: Plan.Keys) -> String { Plan.measuringLine(for: circuit, record: nil, keys: keys) ?? "" }
        #expect(line(.none).contains("with a Mapbox or MapTiler key of your own"))
        #expect(
            line(Self.both)
                == "Track Edges… can measure on a satellite picture from Mapbox or MapTiler. It is not kept, "
                + "so Replay has no photo of this circuit to lay under the road.")
        #expect(line(.init(entered: [Self.mapTiler.id])).contains("from MapTiler. It is not kept"))
        let refused = Plan.Keys(entered: [Self.mapbox.id], refused: [Self.mapbox.id])
        #expect(line(refused).hasPrefix("Mapbox refused your key"))
        #expect(line(.init(entered: [Self.mapbox.id], notRead: [Self.mapbox.id])).contains("keychain did not give"))
        // The other's key still works, and is what counts.
        #expect(line(.init(entered: Self.both.entered, refused: [Self.mapbox.id])).contains("It is not kept"))
        #expect(Plan.measuringLine(for: try Self.circuit("US"), record: nil, keys: Self.both) == nil)
    }

    @Test func theButtonOpensTheKeyThatIsInTheWay() throws {
        let circuit = try Self.circuit("GB")
        func wanted(_ keys: Plan.Keys) -> Plan.KeyWanted? {
            Plan.measuringKeyWanted(at: circuit, record: nil, keys: keys)
        }
        #expect(wanted(.none) == .init(source: Self.mapbox, reason: .missing))
        #expect(wanted(Self.both) == nil && wanted(.init(entered: [Self.mapTiler.id])) == nil)
        #expect(
            wanted(.init(entered: [Self.mapTiler.id], refused: [Self.mapTiler.id]))
                == .init(source: Self.mapTiler, reason: .refused))
        #expect(
            wanted(.init(entered: [Self.mapbox.id], notRead: [Self.mapbox.id]))
                == .init(source: Self.mapbox, reason: .notRead))
        #expect(wanted(.init(entered: Self.both.entered, refused: [Self.mapbox.id])) == nil)
    }

    @Test func theSheetSaysWhatItTakesBeforeItAsks() throws {
        let circuit = try Self.circuit("GB")
        let offer = Plan.measuringOffer(at: circuit, record: nil, keys: Self.both)
        for words in [
            "No open aerial photos for this country (United Kingdom).", "asks Mapbox, and then MapTiler,",
            "The picture is not kept", "up to 1,000 requests on your account",
        ] {
            #expect(offer.contains(words), "\(words)")
        }
        #expect(Plan.measuringOffer(at: circuit, record: nil, keys: .none).contains("with a key of your own"))
        let american = try Self.circuit("US")
        #expect(
            Plan.measuringOffer(at: american, record: try Self.record(none: [.usgs]), keys: Self.both, now: Self.now)
                .hasPrefix("Nobody who has open aerial photos has one of this circuit."))
    }

    @Test func replaySaysWhyThereIsNoGround() throws {
        let circuit = try Self.circuit("GB")
        var edges = TrackEdges(
            left: [], right: [], source: .init(kind: .aerialPhoto, detail: Self.mapbox.credit), measured: Self.now)
        #expect(
            Plan.whyNoGround(at: circuit, record: nil, edges: edges)?.contains("from Mapbox, which is not kept") == true
        )
        edges.source.detail = "USGS NAIP, 2022"
        #expect(Plan.whyNoGround(at: circuit, record: nil, edges: edges) == nil)
        #expect(Plan.whyNoGround(at: circuit, record: nil, edges: nil) == nil)
    }

    /// Edges that a picture was too unclear for are measured again when an open photo comes.
    @Test func anOpenPhotoThatComesLaterIsMeasured() throws {
        let circuit = try #require(CircuitCatalog.circuit(id: "Q6415707"))
        var record = AerialPhotoRecord(circuit: circuit.id, asked: AerialPhotoTilesFetchTests.box, fetched: Self.now)
        (record.picture, record.extent) = ("q1.jpg", AerialPhotoTilesFetchTests.box)
        var entry = AerialPhotoPlanTests.session(at: circuit.id, day: 3)
        entry.bestLap = 80
        let note = EdgeNote(session: entry.id, refusal: .unclear)
        let due = EdgeMeasurementPlan.due(
            in: [entry], photos: [circuit.id: record], notes: [circuit.id: note], source: { _ in nil },
            hasEdges: { _ in false })
        #expect(due.count == 1)
    }
}
