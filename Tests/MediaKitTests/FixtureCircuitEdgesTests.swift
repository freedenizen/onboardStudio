import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// The photo the UI tests measure (#918): `Tests/Fixtures/.aerial/circuit.png`, painted by
/// `Scripts/make-aerial-fixture.py` for the fixture session at a circuit.
@Suite("The edges of the fixture's circuit (#918)")
struct FixtureCircuitEdgesTests {
    static let session = Result {
        try FormatDetector.importSession(at: GripTurnNamesTests.csv, options: SessionBuilder.Options())
    }

    static func photo(from source: AerialPhotoSource = .usgs) throws -> AerialPhoto {
        let session = try session.get()
        let circuit = try #require(CircuitCatalog.identify(session)).circuit
        let driven = try #require(AerialPhotoLookup.driven(in: session))
        let box = try #require(AerialPhotoLookup.box(for: driven, at: circuit))
        let image = try #require(AerialPhotoStore.image(from: try AerialPhotoStoreTests.fixture("circuit.png")))
        let size = AerialPhotoLookup.pixelSize(of: box)
        #expect(image.width == size.width && image.height == size.height, "painted for another box")
        let record = AerialPhotoRecord(circuit: circuit.id, asked: box, source: source.id)
        return try #require(AerialPhoto(record: record, extent: box, image: image))
    }

    @Test func theRoadIsMeasuredWithThreeStretchesToCheck() throws {
        let laps = try #require(EdgeMeasurement.Laps(of: try Self.session.get()))
        let edges = try EdgeMeasurement.measure(try Self.photo(), along: laps).get()
        #expect(edges.stretchesToCheck == 3 && !edges.adjustedByHand)
        #expect(CircuitEdgesLine.make(edges) == "Track edges measured from the aerial photo; 3 stretches to check.")
        // As the sheet opens on them: 5.5 m to the left of the laps and 6.5 m to the right, all the way round.
        let offsets = try #require(EdgeOffsets.read(edges, reference: laps.reference, laps: laps.all))
        #expect(offsets.left.allSatisfy { $0.standing != .estimated && abs($0.offset - 5.5) < 0.9 })
        #expect(offsets.right.allSatisfy { $0.standing != .estimated && abs($0.offset - 6.5) < 0.9 })
        let runs = [TrackEdges.Side.left, .right].map { side in
            offsets.line.runs { offsets[side][$0].standing == .uncertain }.count
        }
        #expect(runs == [2, 1], "the shadows on the left, the other tarmac on the right")
    }

    /// What `TrackEdgesUITests` reads in Coaching: the slow lap's corners on the road between those edges.
    @Test func coachingDrawsBothCornersOnThatRoad() throws {
        let session = try Self.session.get()
        let laps = try #require(EdgeMeasurement.Laps(of: session))
        let edges = try EdgeMeasurement.measure(try Self.photo(), along: laps).get()
        let road = try #require(TrackModel.make(reference: laps.reference, laps: laps.all, edges: edges))
        let slow = try #require(session.laps.first { $0.number == 3 })
        let analysis = try #require(CoachingAnalysis.analyse(lap: slow, reference: .sessionBest, in: session))
        #expect(analysis.top.count == 2)
        for corner in analysis.corners {
            let picture = CornerPicture(analysis: analysis, comparison: corner, road: road)
            #expect(Set(picture.edges.map(\.side)) == [.left, .right] && picture.surface.count == 1)
            #expect(picture.isPartUncertain && !picture.isPartOfTheRoadUnknown, "a shadow lies over each")
            // The laps run 5.5 m from the left edge and 6.5 m from the right, and both corners go right.
            let room = Dictionary(uniqueKeysWithValues: picture.room.map { ($0.place, $0.metres) })
            #expect(abs((room[.apex] ?? 0) - 6.5) < 0.9 && abs((room[.exit] ?? 0) - 5.5) < 0.9)
        }
    }

    /// #942: the edges say whose photo they were measured on, in the words its licence asks for.
    @Test func theEdgesKeepTheCreditOfTheirPhoto() throws {
        let laps = try #require(EdgeMeasurement.Laps(of: try Self.session.get()))
        let edges = try EdgeMeasurement.measure(try Self.photo(from: .spain), along: laps).get()
        #expect(edges.source == .init(kind: .aerialPhoto, detail: "PNOA CC-BY 4.0 scne.es"))
        #expect(edges.mayBeHandedOn)
        // And on a company's satellite picture, that they are for the driver alone.
        let own = try EdgeMeasurement.measure(try Self.photo(from: .mapbox), along: laps).get()
        #expect(own.source.detail == "© Mapbox © OpenStreetMap © Maxar" && !own.mayBeHandedOn)
    }
}
