import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Which circuits' edges are measured with nobody asking (#918).
@Suite("When edges are measured (#918)")
struct EdgeMeasurementPlanTests {
    /// One the catalogue has, and one the photos do not cover.
    static let sonoma = CircuitCatalog.search("Sonoma").first?.id ?? ""
    static let silverstone = CircuitCatalog.search("Silverstone").first?.id ?? ""

    static func entry(_ circuit: String?, _ configuration: String? = nil, added: Double, best: Double? = 100)
        -> LogbookEntry
    {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/\(added).csv", contentHash: "\(added)", byteCount: 1, importerID: "test"),
            circuitID: circuit, bestLap: best, added: Date(timeIntervalSince1970: added))
        entry.configuration = configuration
        return entry
    }

    static func photo(_ picture: String? = "a.jpg") throws -> [String: AerialPhotoRecord] {
        let box = try #require(GeoBox(west: -122.47, south: 38.15, east: -122.44, north: 38.17))
        var record = AerialPhotoRecord(circuit: sonoma, asked: box)
        record.picture = picture
        record.extent = picture == nil ? nil : box
        return [sonoma: record]
    }

    static func due(
        _ entries: [LogbookEntry], photos: [String: AerialPhotoRecord]? = nil, notes: [String: EdgeNote] = [:],
        edges: Set<String> = []
    ) throws -> [EdgeMeasurementPlan.Due] {
        EdgeMeasurementPlan.due(
            in: entries, photos: try photos ?? photo(), notes: notes, source: { _ in nil },
            hasEdges: edges.contains)
    }

    @Test func aPhotoAndASessionAndNoEdgesAreMeasured() throws {
        let entries = [Self.entry(Self.sonoma, added: 1), Self.entry(Self.sonoma, added: 2)]
        let due = try Self.due(entries)
        #expect(due.map(\.key) == [Self.sonoma] && due.first?.picture == "a.jpg")
        #expect(due.first?.sessions.newest == entries[1])
        #expect(try Self.due(entries, photos: [:]).isEmpty && Self.due(entries, photos: Self.photo(nil)).isEmpty)
        // No lap to measure along, and places nobody has a photo of.
        #expect(try Self.due([Self.entry(Self.sonoma, added: 1, best: nil)]).isEmpty)
        #expect(try Self.due([Self.entry(nil, added: 1), Self.entry(Self.silverstone, added: 1)]).isEmpty)
    }

    /// Whatever is there stays: measured before, adjusted by hand, or from somebody else's file.
    @Test func edgesThatAreThereAreLeftAlone() throws {
        let entries = [Self.entry(Self.sonoma, added: 1)]
        #expect(try Self.due(entries, edges: [Self.sonoma]).isEmpty)
        #expect(try Self.due(entries + [Self.entry(Self.sonoma, added: 9)], edges: [Self.sonoma]).isEmpty)
    }

    /// They share the photo and not the edges.
    @Test func eachConfigurationIsMeasuredFromItsOwnSession() throws {
        let club = Self.entry(Self.sonoma, "Club", added: 5)
        let key = LogbookFilter.circuitKey(of: club)
        let full = Self.entry(Self.sonoma, added: 3)
        #expect(try Self.due([full, club]).map(\.sessions.reference) == [club, full])
        #expect(try Self.due([full, club]).allSatisfy(\.sessions.others.isEmpty))
        #expect(try Self.due([full, club], edges: [Self.sonoma]).map(\.key) == [key])
    }

    @Test func aRefusalHoldsUntilThereIsSomethingNew() throws {
        let tried = Self.entry(Self.sonoma, added: 5)
        let older = Self.entry(Self.sonoma, added: 2)
        let notes = [Self.sonoma: EdgeNote(session: tried.id, picture: "a.jpg", refusal: .unclear)]
        #expect(try Self.due([older, tried], notes: notes).isEmpty, "nor is an older session tried in its place")
        let newer = Self.entry(Self.sonoma, added: 6)
        #expect(try Self.due([older, tried, newer], notes: notes).map(\.sessions.newest) == [newer])
        #expect(
            try Self.due([older, tried], photos: Self.photo("b.jpg"), notes: notes).map(\.sessions.newest) == [tried])
    }

    @Test func removedEdgesDoNotComeBackByThemselves() throws {
        let notes = [Self.sonoma: EdgeNote(isRemoved: true)]
        let entries = [Self.entry(Self.sonoma, added: 5), Self.entry(Self.sonoma, added: 6)]
        #expect(try Self.due(entries, photos: Self.photo("b.jpg"), notes: notes).isEmpty)
    }

    @Test func notesAreKeptBesideThePhotos() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            #expect(store.edgeNotes()?.isEmpty == true)
            let note = EdgeNote(session: UUID(), picture: "a.jpg", refusal: .unclear)
            try store.setEdgeNote(note, for: "Q1")
            try store.setEdgeNote(EdgeNote(isRemoved: true), for: "Q1/club")
            #expect(store.edgeNotes() == ["Q1": note, "Q1/club": EdgeNote(isRemoved: true)])
            #expect(store.records().isEmpty, "and are not taken for a photo's record")
            try store.setEdgeNote(nil, for: "Q1")
            #expect(store.edgeNotes()?.keys.sorted() == ["Q1/club"])
        }
    }

    /// A note this build does not understand, from a later one, neither hides the others nor is lost.
    @Test func aNoteFromALaterBuildIsReadAsFarAsItGoes() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let tried = Self.entry(Self.sonoma, added: 5)
            let file = store.directory.appending(path: "edge-notes.json")
            let text = """
                {"Q1": {"isRemoved": true}, "Q2": {"isRemoved": "yes, by hand"}, "Q3": 7,
                 "\(Self.sonoma)": {"session": "\(tried.id)", "picture": "a.jpg", "refusal": "tooSnowy",
                 "isRemoved": false, "depth": 3}}
                """
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
            let notes = try #require(store.edgeNotes())
            #expect(notes["Q1"]?.isRemoved == true && notes["Q2"]?.isRemoved == true && notes["Q3"]?.isRemoved == true)
            #expect(notes[Self.sonoma] == EdgeNote(session: tried.id, picture: "a.jpg", refusal: nil))
            #expect(try Self.due([tried], notes: notes).isEmpty, "refused, whatever the reason was")
            let newer = Self.entry(Self.sonoma, added: 6)
            #expect(try Self.due([tried, newer], notes: notes).map(\.sessions.newest) == [newer])
            try store.setEdgeNote(EdgeNote(isRemoved: true), for: "Q9")
            try store.setEdgeNote(nil, for: "Q1")
            let kept = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            #expect(kept.keys.sorted() == ["Q2", "Q3", "Q9", Self.sonoma].sorted())
            let later = kept[Self.sonoma] as? [String: Any]
            #expect(later?["refusal"] as? String == "tooSnowy" && later?["depth"] as? Int == 3)
        }
    }

    @Test func aFileThatCannotBeReadIsNotWrittenOver() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let file = store.directory.appending(path: "edge-notes.json")
            let damaged = Data(#"{"Q1": {"isRemoved": tr"#.utf8)
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            try damaged.write(to: file)
            #expect(store.edgeNotes() == nil, "so nothing is measured by itself")
            #expect(throws: (any Error).self) { try store.setEdgeNote(EdgeNote(isRemoved: true), for: "Q2") }
            #expect(try Data(contentsOf: file) == damaged)
        }
    }

    /// While edges are measured somebody may take them away, draw some, or add a session.
    @Test func whatIsNoLongerDueWhenItIsMeasuredIsNotKept() throws {
        let entries = [Self.entry(Self.sonoma, added: 5)]
        let due = try #require(try Self.due(entries).first)
        #expect(EdgeMeasurementPlan.isWanted(due, now: try Self.due(entries)))
        let removed = try Self.due(entries, notes: [Self.sonoma: EdgeNote(isRemoved: true)])
        #expect(!EdgeMeasurementPlan.isWanted(due, now: removed))
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Self.due(entries, edges: [Self.sonoma])))
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Self.due(entries, photos: Self.photo("b.jpg"))))
        let newer = try Self.due(entries + [Self.entry(Self.sonoma, added: 6)])
        #expect(!newer.isEmpty && !EdgeMeasurementPlan.isWanted(due, now: newer))
    }

    /// The whole way from a picture in the store to edges in the library.
    @Test func aKeptPhotoIsMeasuredAlongASession() async throws {
        let session = PaintedCircuit().session()
        let laps = try #require(EdgeMeasurement.Laps(of: session))
        #expect(laps.all.count == 6)
        #expect(EdgeMeasurement.Laps(of: TelemetrySession(info: session.info, channels: [], laps: [])) == nil)
        try await AerialPhotoStoreTests.withStore { store in
            // The fixture's photo is of somewhere else.
            let record = try await AerialPhotoStoreTests.Service().fetcher(store).fetch(
                try AerialPhotoStoreTests.box(), for: "Q1", from: [.usgs])
            let photo = try #require(store.photo(for: record.circuit))
            #expect(EdgeMeasurement.measure(photo, along: laps) == .failure(.notCovered))
            #expect(EdgeMeasurement.measure(photo, along: nil) == .failure(.noLap))
        }
    }
}
