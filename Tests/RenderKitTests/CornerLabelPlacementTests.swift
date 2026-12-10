import CoreGraphics
import CoreVideo
import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import RenderKit

/// #819: corner numbers beside the line, in the picture.
extension TrackMapDisplayTests {
    /// #819: each number beside the line, on the outside of its bend.
    @Test func cornerNumbersBesideTheLine() throws {
        var params = TrackMapParams(backgroundColor: .faceDark)
        params.trace = .referenceLap
        params.showCornerNumbers = true
        try GoldenImage.assertMatches(try render(params), named: "trackmap-corners-beside-the-line")
    }

    /// #819: a small map whose turns stand close together — a turn added between two others —
    /// writes their numbers apart, and off the line.
    @Test func closeCornerNumbersOnASmallMap() throws {
        var params = TrackMapParams(backgroundColor: .faceDark)
        params.trace = .referenceLap
        params.showCornerNumbers = true
        params.showSectorTicks = true
        let plan = RenderPlan(
            outputWidth: 160, outputHeight: 160, frameRate: 30, videoLayers: [],
            overlays: [renderer(params, session: CloseTurns.session)])
        let frame = try FrameCompositor(plan: plan).renderFrame(sources: [:], time: 5)
        try GoldenImage.assertMatches(frame, named: "trackmap-corners-close-small")
    }
}

/// The square with its turns set by hand, two pairs of them 12 m apart: the turns a driver adds
/// between two the laps found (#794), whose numbers a small map wrote over each other (#819).
enum CloseTurns {
    static let labels: [(String, Double)] = [("1", 100), ("1a", 112), ("2", 200), ("3", 300), ("3a", 312), ("4", 398)]

    static func turn(_ label: String, at travelled: Double) -> TurnName {
        let position = SectorMapSession.point(at: travelled)
        let origin = SectorMapSession.origin
        let metresPerDegreeEast = 111_320 * cos(origin.latitude * .pi / 180)
        return TurnName(
            label: label, latitude: origin.latitude + position.north / 110_540,
            longitude: origin.longitude + position.east / metresPerDegreeEast)
    }

    static let session: TelemetrySession = {
        var session = SectorMapSession.session
        session.turnNames = labels.map { turn($0.0, at: $0.1) }
        session.turnsSetByHand = true
        return session
    }()
}

/// #819: where a track map writes each corner's number.
@Suite("Corner number placement (#819)")
struct CornerLabelPlacementTests {
    /// A line along the x axis with a bend at its middle, and every point of it.
    static let bend: [CGPoint] = (0...40).map { CGPoint(x: Double($0) * 5, y: 100 + abs(Double($0) - 20) * 2) }

    func placement(_ runs: [[CGPoint]] = [Self.bend], frame: CGRect = CGRect(x: 0, y: 0, width: 200, height: 200))
        -> CornerLabelPlacement
    {
        CornerLabelPlacement(runs: runs, lineHalfWidth: 1.5, frame: frame, gap: 2)
    }

    @Test func aNumberGoesOnTheOutsideOfItsBend() throws {
        // The bend's apex is at (100, 100) and it opens downwards (larger y), so its outside is up.
        let out = try #require(placement().outside(of: CGPoint(x: 100, y: 100)))
        #expect(out.y < -0.9)
        let box = try #require(
            placement().place(apexes: [CGPoint(x: 100, y: 100)], sizes: [CGSize(width: 12, height: 10)]).first)
        #expect(box.maxY < 100)
    }

    @Test func numbersClearTheLine() throws {
        let apexes = [CGPoint(x: 50, y: 120), CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 120)]
        let boxes = placement().place(apexes: apexes, sizes: Array(repeating: CGSize(width: 14, height: 10), count: 3))
        for box in boxes { #expect(placement().clearance(of: box) >= 1.5, "\(box) sits on the line") }
    }

    @Test func closeCornersKeepTheirNumbersApart() throws {
        // Five corners 4 pt apart along the line, each number bigger than the gap between them.
        let apexes = (0..<5).map { CGPoint(x: 90 + Double($0) * 4, y: Self.bend[18 + $0].y) }
        let sizes = Array(repeating: CGSize(width: 16, height: 12), count: apexes.count)
        let boxes = placement().place(apexes: apexes, sizes: sizes)
        #expect(boxes.count == apexes.count, "A number was left out")
        for (i, a) in boxes.enumerated() {
            for b in boxes[(i + 1)...] { #expect(!a.intersects(b), "\(a) and \(b) overlap") }
            #expect(placement().clearance(of: a) >= 1.5, "\(a) sits on the line")
            #expect(CGRect(x: 0, y: 0, width: 200, height: 200).contains(a), "\(a) is off the map")
        }
    }

    @Test func numbersKeepClearOfTheSectorTicksNumbers() throws {
        let tick = CGRect(x: 92, y: 80, width: 16, height: 12)
        let box = try #require(
            placement().place(
                apexes: [CGPoint(x: 100, y: 100)], sizes: [CGSize(width: 14, height: 10)], obstacles: [tick]
            )
            .first)
        #expect(!box.intersects(tick))
    }

    @Test func withNoRoomEveryNumberIsStillWritten() throws {
        // A map far too small for its numbers: each is still placed, inside it where it can be.
        let frame = CGRect(x: 0, y: 0, width: 30, height: 30)
        let line = (0...6).map { CGPoint(x: Double($0) * 5, y: 15) }
        let apexes = [CGPoint(x: 10, y: 15), CGPoint(x: 15, y: 15), CGPoint(x: 20, y: 15)]
        let boxes = placement([line], frame: frame).place(
            apexes: apexes, sizes: Array(repeating: CGSize(width: 14, height: 12), count: 3))
        #expect(boxes.count == 3)
    }

    @Test func everyCloseTurnIsNumbered() throws {
        // The golden's session: every turn set by hand has its number, the close ones included.
        var params = TrackMapParams()
        params.trace = .referenceLap
        params.showCornerNumbers = true
        let renderer = TrackMapRenderer(
            context: ObjectContext(
                objectID: DisplayObjectID(UUID()), frame: UnitRect(x: 0, y: 0, width: 1, height: 1), opacity: 1,
                sampler: TelemetrySampler(session: CloseTurns.session), sync: .identity, cache: RenderCache()),
            params: params)
        #expect(Set(renderer.marks.labels) == Set(CloseTurns.labels.map(\.0)), "\(renderer.marks.labels)")
    }
}
