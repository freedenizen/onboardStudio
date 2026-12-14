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

/// #862: a narrow loop's two turns close together near its end, the first named a character longer
/// than the second. Placed in turn order, the wider number took the place inside the loop beside
/// the second turn, whose number went up across the other straight.
extension TrackMapDisplayTests {
    @Test func aNumberStaysByItsOwnBendOnANarrowLoop() throws {
        // The number moved is a few dozen pixels of a small map, under the usual 1% allowance.
        try GoldenImage.assertMatches(
            try renderNarrowLoop(inTurnOrder: false), named: "trackmap-corners-own-bend", maxDifferentFraction: 0.001)
    }

    /// A map saved before #862 (schema 15, format 4) places its numbers in turn order as it did,
    /// the second turn's across the other straight.
    @Test func aMapSavedBeforeKeepsItsNumbersInTurnOrder() throws {
        let old = try renderNarrowLoop(inTurnOrder: true)
        try GoldenImage.assertMatches(old, named: "trackmap-corners-turn-order", maxDifferentFraction: 0.001)
        // Not the picture a map made since draws.
        let since = try #require(GoldenImage.image(from: try renderNarrowLoop(inTurnOrder: false)))
        let comparison = GoldenImage.Comparison(name: "turn order against own bend", maxDifferentFraction: 0.001)
        #expect(
            GoldenImage.rejection(of: try #require(GoldenImage.image(from: old)), against: since, comparison) != nil)
    }

    func renderNarrowLoop(inTurnOrder: Bool) throws -> CVPixelBuffer {
        var params = TrackMapParams(backgroundColor: .faceDark)
        params.trace = .referenceLap
        params.showCornerNumbers = true
        params.labelScale = 0.11
        params.legacyCornerLabelsInTurnOrder = inTurnOrder
        let plan = RenderPlan(
            outputWidth: 300, outputHeight: 120, frameRate: 30, videoLayers: [],
            overlays: [renderer(params, session: NarrowLoop.session)])
        return try FrameCompositor(plan: plan).renderFrame(sources: [:], time: 5)
    }
}

/// A loop 20 m wide and 310 m long, two laps of it: east along a straight with two small bends
/// 10 m apart bulging north, round a half circle, back west, and round again. Its turns are set by
/// hand on the bends, `4a` and then `5`.
enum NarrowLoop {
    static let length = 290.0
    static let radius = 10.0
    static let turns: [(String, Double)] = [("4a", 265), ("5", 275)]
    static var lap: Double { 2 * length + 2 * .pi * radius }
    static let origin = (latitude: 45.0, longitude: -122.0)

    static func bump(_ east: Double) -> Double {
        turns.reduce(0) { $0 + 3 * max(0, 1 - abs(east - $1.1) / 6) }
    }

    /// Metres east and north of `origin` after `travelled` metres of a lap.
    static func point(at travelled: Double) -> (east: Double, north: Double) {
        let s = travelled.truncatingRemainder(dividingBy: lap)
        if s < length { return (s, bump(s)) }
        if s < length + .pi * radius {
            let angle = (s - length) / radius - .pi / 2
            return (length + radius * cos(angle), radius + radius * sin(angle))
        }
        if s < 2 * length + .pi * radius { return (length - (s - length - .pi * radius), 2 * radius) }
        let angle = (s - 2 * length - .pi * radius) / radius + .pi / 2
        return (radius * cos(angle), radius + radius * sin(angle))
    }

    static func latitude(_ north: Double) -> Double { origin.latitude + north / 110_540 }
    static func longitude(_ east: Double) -> Double {
        origin.longitude + east / (111_320 * cos(origin.latitude * .pi / 180))
    }

    static let session: TelemetrySession = {
        let speed = 20.0
        var times: [Double] = []
        var latitudes: [Double] = []
        var longitudes: [Double] = []
        var distances: [Double] = []
        var laps: [Lap] = []
        for number in 0..<2 {
            var into = 0.0
            while into < lap {
                let position = point(at: into)
                times.append((Double(number) * lap + into) / speed)
                latitudes.append(latitude(position.north))
                longitudes.append(longitude(position.east))
                distances.append(Double(number) * lap + into)
                into += 1
            }
            laps.append(
                Lap(
                    number: number + 1, start: Double(number) * lap / speed, end: Double(number + 1) * lap / speed,
                    isComplete: true))
        }
        times.append(2 * lap / speed)
        latitudes.append(origin.latitude)
        longitudes.append(origin.longitude)
        distances.append(2 * lap)
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: latitudes),
                Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: longitudes),
                Channel(role: .distance, name: "d", unit: .meters, times: times, values: distances),
            ],
            laps: laps)
        session.turnNames = turns.map { label, travelled in
            let position = point(at: travelled)
            return TurnName(label: label, latitude: latitude(position.north), longitude: longitude(position.east))
        }
        session.turnsSetByHand = true
        return session
    }()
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

/// #862: a corner's number stays by its own bend, never beside another stretch of the outline.
@Suite("Corner numbers by their own bends (#862)")
struct CornerNumbersByTheirBendsTests {
    /// Two straights 32 pt apart, joined round the left of the map, the lower one with two bends
    /// 12 pt apart bulging up towards the other: the narrow loop of a circuit's far end, its turns
    /// numbered on the inside of the loop. The map stops 13 pt past the second bend.
    enum TwoStretches {
        static let frame = CGRect(x: 0, y: 0, width: 125, height: 120)
        static let apexes = [CGPoint(x: 100, y: 97), CGPoint(x: 112, y: 97)]

        static func bump(_ x: Double, at apex: CGPoint) -> Double { 3 * max(0, 1 - abs(x - apex.x) / 5) }

        /// The stretch with the bends, from the right of the map to the left.
        static let lower: [CGPoint] = stride(from: frame.maxX, through: 0, by: -1).map { (x: Double) -> CGPoint in
            CGPoint(x: x, y: 100 - bump(x, at: apexes[0]) - bump(x, at: apexes[1]))
        }
        /// The way round, and the other stretch back to the right.
        static let joining: [CGPoint] = stride(from: 98.0, through: 68, by: -2).map { CGPoint(x: 0, y: $0) }
        static let upper: [CGPoint] = stride(from: 2.0, through: frame.maxX, by: 2).map { CGPoint(x: $0, y: 68) }

        static var placement: CornerLabelPlacement {
            CornerLabelPlacement(runs: [lower + joining + upper], lineHalfWidth: 1.5, frame: frame, gap: 2)
        }

        /// The two numbers, the first `firstWidth` wide.
        static func sizes(firstWidth: Double) -> [CGSize] {
            [CGSize(width: firstWidth, height: 10), CGSize(width: 14, height: 10)]
        }
    }

    /// How far `box` is from the nearest point of `stretch`.
    static func distance(_ box: CGRect, from stretch: [CGPoint]) -> Double {
        (1..<stretch.count).map { CornerLabelPlacement.distance(from: stretch[$0 - 1], to: stretch[$0], box: box) }
            .min() ?? .infinity
    }

    @Test func aWiderNeighbourDoesNotPushANumberAcrossAnotherStretch() throws {
        // The first turn's number a character wider: placed in turn order it takes the place above
        // the second turn, whose number went up beside the other straight.
        let placement = TwoStretches.placement
        let sizes = TwoStretches.sizes(firstWidth: 14)
        let inTurnOrder = placement.placeInTurnOrder(apexes: TwoStretches.apexes, sizes: sizes)
        #expect(
            Self.distance(inTurnOrder[1], from: TwoStretches.upper)
                < Self.distance(inTurnOrder[1], from: TwoStretches.lower),
            "The geometry no longer shows the fault: \(inTurnOrder)")

        let boxes = placement.place(apexes: TwoStretches.apexes, sizes: sizes)
        #expect(boxes.count == 2)
        for box in boxes {
            #expect(
                Self.distance(box, from: TwoStretches.lower) < Self.distance(box, from: TwoStretches.upper),
                "\(box) stands by the other stretch")
            #expect(placement.clearance(of: box) >= 1.5, "\(box) sits on the line")
            #expect(TwoStretches.frame.contains(box), "\(box) is off the map")
        }
        #expect(!boxes[0].intersects(boxes[1]), "\(boxes) overlap")
    }

    @Test func aLayoutWhoseNumbersStandByTheirBendsIsKeptAsItWas() throws {
        // The first turn's number a character narrower: both stand by their bends, and the layout
        // is the one placed in turn order, to the point — a saved project draws as it did.
        let placement = TwoStretches.placement
        let sizes = TwoStretches.sizes(firstWidth: 11)
        let boxes = placement.place(apexes: TwoStretches.apexes, sizes: sizes)
        for box in boxes {
            #expect(Self.distance(box, from: TwoStretches.lower) < Self.distance(box, from: TwoStretches.upper))
        }
        #expect(boxes == placement.placeInTurnOrder(apexes: TwoStretches.apexes, sizes: sizes))

        // And #819's own layouts.
        let bend = CornerLabelPlacementTests.bend
        let close = CornerLabelPlacement(
            runs: [bend], lineHalfWidth: 1.5, frame: CGRect(x: 0, y: 0, width: 200, height: 200), gap: 2)
        let apexes = (0..<5).map { CGPoint(x: 90 + Double($0) * 4, y: bend[18 + $0].y) }
        let closeSizes = Array(repeating: CGSize(width: 16, height: 12), count: apexes.count)
        #expect(
            close.place(apexes: apexes, sizes: closeSizes) == close.placeInTurnOrder(apexes: apexes, sizes: closeSizes))
    }

    @Test func aMapWithNoLineKeepsItsNumbersWhereTheyWere() throws {
        // Corners and nothing drawn — no run, or a run of one point: there is no bend to stand by,
        // and the numbers go where the first placement puts them.
        let apexes = TwoStretches.apexes
        let sizes = TwoStretches.sizes(firstWidth: 14)
        for runs in [[], [[CGPoint(x: 100, y: 97)]]] as [[[CGPoint]]] {
            let placement = CornerLabelPlacement(runs: runs, lineHalfWidth: 1.5, frame: TwoStretches.frame, gap: 2)
            #expect(
                placement.place(apexes: apexes, sizes: sizes)
                    == placement.placeInTurnOrder(apexes: apexes, sizes: sizes))
        }
    }

    @Test func aPointThatDidNotProjectIsPassedOver() throws {
        // A point that is not a number has no place on the map: the numbers are still written.
        let broken = TwoStretches.lower + [CGPoint(x: Double.nan, y: Double.nan)] + TwoStretches.upper
        let placement = CornerLabelPlacement(runs: [broken], lineHalfWidth: 1.5, frame: TwoStretches.frame, gap: 2)
        #expect(placement.place(apexes: TwoStretches.apexes, sizes: TwoStretches.sizes(firstWidth: 14)).count == 2)
        let line = CornerLabelPlacement.Line(runs: placement.runs, closing: 5)
        let bend = placement.bend(at: TwoStretches.apexes[1], size: CGSize(width: 14, height: 10), on: line)
        #expect(bend.holds(CGRect(x: -CGFloat.infinity, y: 0, width: CGFloat.infinity, height: 10)))
        #expect(CornerLabelPlacement.Bend.cells(of: CGRect(x: Double.nan, y: 0, width: 1, height: 1), cell: 10) == nil)
    }

    @Test func theFarLegOfAHairpinIsItsOwnBend() throws {
        // A hairpin round x = 0: in along y = 0, round a 10 pt half circle, out along y = 20. Its
        // apex is the tip, and a number beside either leg stands by the bend.
        let legIn: [CGPoint] = stride(from: 100.0, to: 0, by: -2).map { CGPoint(x: $0, y: 0) }
        let round: [CGPoint] = (0...18).map { step in
            let angle = -Double.pi / 2 - Double(step) * .pi / 18
            return CGPoint(x: 10 * cos(angle), y: 10 + 10 * sin(angle))
        }
        let legOut: [CGPoint] = stride(from: 2.0, through: 100, by: 2).map { CGPoint(x: $0, y: 20) }
        let placement = CornerLabelPlacement(
            runs: [legIn + round + legOut], lineHalfWidth: 1.5, frame: CGRect(x: -50, y: -50, width: 200, height: 120),
            gap: 2)
        let line = CornerLabelPlacement.Line(runs: placement.runs, closing: 5)
        let size = CGSize(width: 12, height: 10)
        let bend = placement.bend(at: CGPoint(x: -10, y: 10), size: size, on: line)
        #expect(bend.holds(CGRect(x: 10, y: 24, width: 12, height: 10)), "Beside the leg out")
        #expect(bend.holds(CGRect(x: 10, y: -14, width: 12, height: 10)), "Beside the leg in")
        #expect(bend.holds(CGRect(x: -26, y: 5, width: 12, height: 10)), "Beyond the tip")
        #expect(bend.holds(CGRect(x: 30, y: 12, width: 12, height: 5)), "Between the legs, nearer the leg out")
    }

    @Test func aStraightReachedOnlyRoundALoopIsAnotherStretch() throws {
        // The same two legs 20 pt apart, but joined 100 pt away: a bend on the lower one does not
        // own the upper, and a number beside the upper is not by its bend.
        let lower: [CGPoint] = stride(from: 0.0, through: 100, by: 2).map { CGPoint(x: $0, y: 20) }
        let joining: [CGPoint] = stride(from: 18.0, through: 2, by: -2).map { CGPoint(x: 100, y: $0) }
        let upper: [CGPoint] = stride(from: 100.0, through: 0, by: -2).map { CGPoint(x: $0, y: 0) }
        let placement = CornerLabelPlacement(
            runs: [lower + joining + upper], lineHalfWidth: 1.5, frame: CGRect(x: -50, y: -50, width: 200, height: 120),
            gap: 2)
        let line = CornerLabelPlacement.Line(runs: placement.runs, closing: 5)
        let bend = placement.bend(at: CGPoint(x: 30, y: 20), size: CGSize(width: 12, height: 10), on: line)
        #expect(bend.holds(CGRect(x: 24, y: 25, width: 12, height: 10)), "Below its own stretch")
        #expect(!bend.holds(CGRect(x: 24, y: -15, width: 12, height: 10)), "Above the other stretch")
        #expect(!bend.holds(CGRect(x: 24, y: 3, width: 12, height: 6)), "Between, nearer the other")
    }

    @Test func everyLapThroughABendIsItsOwn() throws {
        // A whole-session trace draws the bend once a lap, a little apart: a number just outside
        // the outer lap is no nearer another stretch than its own, though the run reaches it a lap
        // later.
        let lap: [CGPoint] = stride(from: 0.0, through: 100, by: 2).map { CGPoint(x: $0, y: 50) }
        let back: [CGPoint] = stride(from: 100.0, through: 0, by: -2).map { CGPoint(x: $0, y: 90) }
        let again: [CGPoint] = stride(from: 0.0, through: 100, by: 2).map { CGPoint(x: $0, y: 51.2) }
        let placement = CornerLabelPlacement(
            runs: [lap + back + again], lineHalfWidth: 1.5, frame: CGRect(x: 0, y: 0, width: 100, height: 100), gap: 2)
        let line = CornerLabelPlacement.Line(runs: placement.runs, closing: 5)
        let bend = placement.bend(at: CGPoint(x: 50, y: 50), size: CGSize(width: 12, height: 10), on: line)
        #expect(bend.holds(CGRect(x: 44, y: 54, width: 12, height: 10)))
    }

    @Test func aLapDrawnEndToEndIsOneLoop() throws {
        // A square drawn from the middle of its foot round to where it began: a turn just after
        // the start owns the line just before it, at the far end of the run.
        let square: [CGPoint] =
            stride(from: 50.0, through: 90, by: 2).map { CGPoint(x: $0, y: 90) }
            + stride(from: 88.0, through: 10, by: -2).map { CGPoint(x: 90, y: $0) }
            + stride(from: 88.0, through: 10, by: -2).map { CGPoint(x: $0, y: 10) }
            + stride(from: 12.0, through: 90, by: 2).map { CGPoint(x: 10, y: $0) }
            + stride(from: 12.0, through: 48, by: 2).map { CGPoint(x: $0, y: 90) }
        let line = CornerLabelPlacement.Line(runs: [square], closing: 5)
        #expect(line.loop[0] != nil)
        let placement = CornerLabelPlacement(
            runs: [square], lineHalfWidth: 1.5, frame: CGRect(x: 0, y: 0, width: 100, height: 100), gap: 2)
        let bend = placement.bend(at: CGPoint(x: 52, y: 90), size: CGSize(width: 12, height: 10), on: line)
        #expect(bend.holds(CGRect(x: 36, y: 93, width: 12, height: 6)), "Beside the end of the lap")
    }
}
