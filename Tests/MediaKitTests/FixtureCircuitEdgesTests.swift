import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// The photo the UI tests measure (#918): `Tests/Fixtures/.aerial/circuit.png`, painted by
/// `Scripts/make-aerial-fixture.py` for the fixture session at a circuit.
@Suite("The edges of the fixture's circuit (#918)")
struct FixtureCircuitEdgesTests {
    static let session = Result {
        try FormatDetector.importSession(at: GripTurnNamesTests.csv, options: SessionBuilder.Options())
    }

    static func photo() throws -> AerialPhoto {
        let session = try session.get()
        let circuit = try #require(CircuitCatalog.identify(session)).circuit
        let driven = try #require(AerialPhotoLookup.driven(in: session))
        let box = try #require(AerialPhotoLookup.box(for: driven, at: circuit))
        let image = try #require(AerialPhotoStore.image(from: try AerialPhotoStoreTests.fixture("circuit.png")))
        let size = AerialPhotoLookup.pixelSize(of: box)
        #expect(image.width == size.width && image.height == size.height, "painted for another box")
        return try #require(AerialPhoto(record: .init(circuit: circuit.id, asked: box), extent: box, image: image))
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
}
