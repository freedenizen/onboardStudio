import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// The painted circuit with all that steps a real circuit's edge without there being anything wrong with it,
/// and the few things that do put it in doubt.
enum AwkwardCircuit {
    typealias Stretch = ClosedRange<Double>

    struct Strip {
        let side: TrackEdges.Side
        let along: Stretch
        let width: Double
    }

    /// Painted red and white, 1.2 m wide, outside the first corner and inside the second.
    static let kerbs: [(side: TrackEdges.Side, along: Stretch)] = [(.left, 222...356), (.right, 590...715)]
    static let kerbWidth = 1.2
    /// More tarmac beyond the road's edge at the exits of the corners, begun and ended at once.
    static let strips = [
        Strip(side: .left, along: 362...412, width: 2.5), Strip(side: .left, along: 4...36, width: 2.8),
        Strip(side: .right, along: 540...574, width: 2.2),
    ]
    /// Dark new tarmac from edge to edge.
    static let patch: Stretch = 496...532
    static let shadow: Stretch = 118...138
    /// A road that leaves to the left at 15 degrees, and a pit lane inside the first straight.
    static let accessRoad = 436.0
    static let accessWidth = 6.0
    static let pitLane: Stretch = 70...200
    static let pitWidth = 5.0

    /// Half as wide again at its widest as at its narrowest.
    static func halfWidth(_ along: Double) -> Double {
        5.75 + 1.15 * sin(along / PaintedCircuit.length * 4 * .pi)
    }

    /// Where the tarmac that belongs to the road ends: a strip is part of it, a kerb is not.
    static func edge(_ side: TrackEdges.Side, at along: Double) -> Double {
        halfWidth(along) + (strips.first { $0.side == side && $0.along.contains(along) }?.width ?? 0)
    }

    /// Metres from the road's middle to the nearer side of the pit lane, which leaves it and comes back over 45 m.
    static func pitLaneStart(_ along: Double) -> Double? {
        guard pitLane.contains(along) else { return nil }
        let into = min(along - pitLane.lowerBound, pitLane.upperBound - along)
        return halfWidth(along) - pitWidth + min(into / 45, 1) * 12
    }

    static func paint(along: Double, right: Double, colour: PaintedCircuit.Colour) -> PaintedCircuit.Colour {
        let side: TrackEdges.Side = right > 0 ? .right : .left
        let out = abs(right)
        var colour = colour
        if out <= edge(side, at: along) { colour = PaintedCircuit.tarmac }
        if patch.contains(along), colour == PaintedCircuit.tarmac { colour *= 0.62 }
        if let start = pitLaneStart(along), right > start, right < start + pitWidth { colour = PaintedCircuit.tarmac }
        let gone = (along - accessRoad) * tan(15 * .pi / 180) + halfWidth(accessRoad)
        if along > accessRoad - 40, along < accessRoad + 100, side == .left, out < gone, out > halfWidth(along),
            out > gone - accessWidth / cos(15 * .pi / 180)
        {
            colour = PaintedCircuit.tarmac
        }
        let beyond = out - halfWidth(along)
        if beyond > 0, beyond < kerbWidth, kerbs.contains(where: { $0.side == side && $0.along.contains(along) }) {
            colour = Int(along / 2) % 2 == 0 ? SIMD3(190, 40, 36) : SIMD3(235, 235, 235)
        }
        if shadow.contains(along), right < -(halfWidth(along) - 4) { colour *= 0.35 }
        return colour
    }

    static var circuit: PaintedCircuit { PaintedCircuit(halfWidth: halfWidth, paint: paint) }

    /// From one edge of the road to the other and back, at up to 13 degrees, close enough to the edge at both
    /// ends of it to matter.
    static func line(_ along: Double) -> Double {
        let places: [(along: Double, right: Double)] = [
            (0, -3), (45, -3), (80, 3), (112, 3), (150, -3), (222, -3), (262, 3), (320, 3), (362, -3), (420, -3),
            (456, 3), (490, 3), (526, -3), (581, -3), (620, 3), (680, 3), (PaintedCircuit.length, -3),
        ]
        let next = places.firstIndex { $0.along >= along } ?? places.count - 1
        guard next > 0 else { return places[0].right }
        let (from, to) = (places[next - 1], places[next])
        let part = (along - from.along) / (to.along - from.along)
        // Smooth at both ends, and half as steep again in the middle.
        return from.right + (to.right - from.right) * part * part * (3 - 2 * part)
    }

    static func session() -> TelemetrySession { circuit.session(spread: 1, about: line) }
}

@Suite("The edges of a circuit as awkward as a real one (#918)")
struct AwkwardCircuitTests {
    struct Place {
        let side: TrackEdges.Side
        let along: Double
        let off: Double
        let isKnown: Bool
    }

    static func places() throws -> [Place] {
        let edges = try EdgeMeasurementTests.measured(AwkwardCircuit.circuit, session: AwkwardCircuit.session())
        return EdgeMeasurementTests.compare(edges, with: AwkwardCircuit.circuit).map { found in
            let edge = AwkwardCircuit.edge(found.side, at: found.along)
            return Place(
                side: found.side, along: found.along, off: found.off + found.halfWidth - edge,
                isKnown: found.standing == .known)
        }
    }

    /// Where the photo has a clear edge that is not the road's: along the pit lane from where it leaves until
    /// there is grass between, the same where it comes back, and at the mouth of the other road.
    static let adjoining: [(side: TrackEdges.Side, along: AwkwardCircuit.Stretch)] = [
        (.right, 64...108), (.right, 160...206), (.left, 426...474),
    ]

    static func isAwkward(_ place: Place) -> Bool {
        let isAdjoining = adjoining.contains { $0.side == place.side && $0.along.contains(place.along) }
        return isAdjoining || place.side == .left && place.along > 112 && place.along < 144
    }

    /// The edge steps at the ends of a strip, and is told to the nearest station or two.
    static func isAtAStep(_ place: Place) -> Bool {
        AwkwardCircuit.strips.contains { strip in
            strip.side == place.side
                && [strip.along.lowerBound, strip.along.upperBound].contains { abs($0 - place.along) < 6 }
        }
    }

    /// The painting is as awkward as it says: the laps cross the road as steeply as they do in life, and the
    /// road is half as wide again in one place as in another.
    @Test func theLapsCrossTheRoadAndItsWidthChanges() {
        let line = stride(from: 0, to: PaintedCircuit.length, by: 1).map(AwkwardCircuit.line)
        let steepest = zip(line, line.dropFirst()).map { atan(abs($1 - $0)) * 180 / .pi }.max() ?? 0
        #expect(steepest > 10 && steepest < 15, "\(steepest)")
        let widths = stride(from: 0, to: PaintedCircuit.length, by: 1).map(AwkwardCircuit.halfWidth)
        #expect((widths.max() ?? 0) > 1.45 * (widths.min() ?? 0))
    }

    /// A photo as clear as this one is not refused, and little is left for a person to look at: only where
    /// other tarmac adjoins the road, and the shadow.
    @Test func onlyWhatIsQuestionableIsInDoubt() throws {
        let places = try Self.places()
        let doubted = places.filter { !$0.isKnown }
        #expect(Double(doubted.count) < 0.15 * Double(places.count), "\(doubted.count) of \(places.count)")
        #expect(doubted.allSatisfy(Self.isAwkward), "\(doubted.filter { !Self.isAwkward($0) })")
        // Each of the four has something in doubt.
        #expect(doubted.contains { $0.side == .left && $0.along < 144 })
        for stretch in Self.adjoining {
            #expect(doubted.contains { $0.side == stretch.side && stretch.along.contains($0.along) }, "\(stretch)")
        }
    }

    /// The edge is where the tarmac ends: inside a kerb, outside a strip, and straight on past new tarmac.
    @Test func whatIsNotInDoubtIsRight() throws {
        let known = try Self.places().filter { $0.isKnown && !Self.isAtAStep($0) }
        let worst = known.map { abs($0.off) }.max() ?? .infinity
        #expect(worst < EdgeMeasurementTests.near, "off by \(worst) m")
        for kerb in AwkwardCircuit.kerbs {
            let edge = known.filter { $0.side == kerb.side && kerb.along.contains($0.along) }.map(\.off)
            #expect(edge.count > 25 && (edge.max() ?? 9) < AwkwardCircuit.kerbWidth / 2 + 0.3, "\(edge.max() ?? 9)")
        }
    }

    /// Carried on beside the other edge, and not evenly in metres from a lap that crosses the road meanwhile: a
    /// stretch in doubt is never well inside the road, nor out on the other tarmac.
    @Test func whatIsInDoubtIsHeldToTheRoad() throws {
        let doubted = try Self.places().filter { !$0.isKnown }
        let worst = doubted.map { abs($0.off) }.max() ?? .infinity
        #expect(worst < 1.1, "off by \(worst) m")
    }
}
