import Foundation
import ProjectModel
import Testing

@testable import MediaKit
@testable import TelemetryKit

/// An edge is never drawn inside where the laps of the circuit went (#956), on pictures painted here.
@Suite("Edges and where every session's laps went (#956)")
struct EdgesInsideLapsTests {
    /// Through this stretch some laps run wide.
    static let wide = 90.0...130.0

    /// `metres` to the right through `stretch`, there and back over 20 m either side of it.
    static func running(_ metres: Double, through stretch: ClosedRange<Double> = wide) -> (Double) -> Double {
        { along in
            let away = max(stretch.lowerBound - along, along - stretch.upperBound, 0)
            let part = max(1 - away / 20, 0)
            return metres * part * part * (3 - 2 * part)
        }
    }

    /// Two laps wide, as few as count and a few among the others: what tarmac looks like is learned from them all.
    static func profiles(
        _ circuit: PaintedCircuit, laps: Int = 2, wide metres: Double, through stretch: ClosedRange<Double> = wide
    ) -> [LapProfile] {
        PaintedCircuit.profiles(of: circuit.session(laps: laps, spread: 0.5, about: running(metres, through: stretch)))
    }

    /// Measured along `circuit`'s own laps down the middle, with `others` saying with them where the car went.
    static func measured(
        _ circuit: PaintedCircuit, others: [LapProfile] = [], areSound: Bool = true,
        options: EdgeMeasurement.Options = .init()
    ) throws -> EdgeOffsets {
        let (pixels, extent) = try circuit.picture()
        let own = PaintedCircuit.profiles(of: circuit.session())
        let laps = EdgeMeasurement.Laps(
            reference: try #require(own.first), all: own, driven: own + others, areSound: areSound)
        return try EdgeMeasurement.offsets(on: pixels, covering: extent, along: laps, options: options).get()
    }

    /// The right edge's places along `stretch`.
    static func right(_ edges: EdgeOffsets, along stretch: ClosedRange<Double> = wide) -> [EdgeOffsets.Place] {
        edges.right.indices.compactMap { index in
            stretch.contains(PaintedCircuit.whereabouts(of: edges.line.points[index]).along) ? edges.right[index] : nil
        }
    }

    // MARK: - In doubt

    /// Other tarmac beside the road, so the edge is in doubt there; another day's laps used some of it.
    @Test func anEdgeInDoubtIsHeldOutsideAnotherSessionsLaps() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 70 && along < 150 && right > 0 && right < 17 ? PaintedCircuit.tarmac : colour
        })
        let alone = Self.right(try Self.measured(circuit))
        #expect(alone.allSatisfy { $0.standing == .uncertain && $0.offset < 8 })
        let edges = try Self.measured(circuit, others: Self.profiles(circuit, wide: 9))
        let places = Self.right(edges)
        #expect(places.count > 8 && places.allSatisfy { $0.standing == .uncertain && $0.offset > 10 })
        #expect(edges.left == (try Self.measured(circuit)).left, "nobody went beyond the other one")
    }

    // MARK: - Sure

    /// The photo has a clear edge 6 m out, and laps went 9 m out: one of the two is wrong, and somebody has to look.
    @Test func aSureEdgeWellInsideTheLapsIsOneToCheck() throws {
        let circuit = PaintedCircuit()
        #expect(Self.right(try Self.measured(circuit)).allSatisfy { $0.standing == .known && $0.offset < 8 })
        let edges = try Self.measured(circuit, others: Self.profiles(circuit, wide: 9))
        let places = Self.right(edges)
        #expect(places.allSatisfy { $0.standing == .uncertain && $0.offset > 10 }, "\(places)")
        #expect(edges.edges(source: .init(kind: .aerialPhoto))?.stretchesToCheck == 1)
        // Away from there it is what it was.
        #expect(Self.right(edges, along: 200...700).allSatisfy { $0.standing == .known })
        #expect(edges.left.allSatisfy { $0.standing == .known })
    }

    /// However short the stretch: a way across it is not as good as known when the laps say otherwise.
    @Test func aShortOneIsToo() throws {
        let circuit = PaintedCircuit()
        let laps = PaintedCircuit.profiles(
            of: circuit.session(laps: 2, spread: 0.5, about: Self.running(8.8, through: 110...111)))
        let edges = try Self.measured(circuit, others: laps)
        let places = Self.right(edges, along: 80...140).map { ($0.standing, $0.offset) }
        #expect(edges.edges(source: .init(kind: .aerialPhoto))?.stretchesToCheck == 1, "\(places)")
    }

    /// With a wheel on the kerb, or by the GPS and the photo: the photo is believed.
    @Test func anEdgeALittleInsideTheLapsStaysSure() throws {
        let circuit = PaintedCircuit()
        let near = Self.profiles(circuit, wide: 6)
        let edges = try Self.measured(circuit, others: near)
        #expect(edges.line.driven.compactMap { $0?.right }.max() ?? 0 > 7.4, "half a car beyond the edge")
        #expect(edges.right == (try Self.measured(circuit)).right)
        // How much is a little is for the options to say.
        var strict = EdgeMeasurement.Options()
        strict.lapTolerance = 0.5
        let held = Self.right(try Self.measured(circuit, others: near, options: strict))
        #expect(held.contains { $0.standing == .uncertain })
    }

    /// Longer than a stretch in doubt may be: the laps say where the edge is not, and it is held outside them. It is
    /// to check, and not left out as one the photo shows nothing of.
    @Test func aLongStretchTheLapsContradictIsMeasured() throws {
        let circuit = PaintedCircuit(halfWidth: { _ in 5 })
        let long = 150.0...560.0
        let edges = try Self.measured(circuit, others: Self.profiles(circuit, wide: 9, through: long))
        #expect(edges.right.allSatisfy { $0.standing != .estimated })
        let places = Self.right(edges, along: long)
        #expect(Double(places.count) * edges.line.step > EdgeMeasurement.Options().longestUncertain)
        #expect(places.allSatisfy { $0.standing == .uncertain && $0.offset > 9 })
        #expect(edges.edges(source: .init(kind: .aerialPhoto))?.stretchesToCheck == 1)
    }

    /// Other tarmac beside the road for as long, which nothing in the photo tells from it. Left out where the laps kept
    /// away from the edge; to check where they went along it, since an estimate would only have them to go by.
    @Test func aLongStretchInDoubtIsMeasuredWhereTheLapsBearItOut() throws {
        let long = 180.0...520.0
        let circuit = PaintedCircuit(
            halfWidth: { _ in 6 },
            paint: { along, right, colour in long.contains(along) && right > 0 ? PaintedCircuit.tarmac : colour })
        let along = 200.0...500.0
        func measured(areSound: Bool) throws -> EdgeOffsets {
            let laps = Self.profiles(circuit, laps: 4, wide: 4, through: long)
            return try Self.measured(circuit, others: laps, areSound: areSound)
        }
        #expect(try Self.right(Self.measured(circuit), along: along).allSatisfy { $0.standing == .estimated })
        let borneOut = try measured(areSound: true)
        #expect(Self.right(borneOut, along: along).allSatisfy { $0.standing == .uncertain })
        // From the middle of the road, which the lap measured along goes from side to side of.
        let fromMiddle = zip(borneOut.line.points, borneOut.right)
            .map { (place: PaintedCircuit.whereabouts(of: $0), edge: $1) }
            .filter { along.contains($0.place.along) }.map { $0.place.right + $0.edge.offset }
        #expect(fromMiddle.count > 70 && fromMiddle.allSatisfy { abs($0 - 6) < 1 }, "\(fromMiddle)")
        // Not by laps that do not know where they went.
        #expect(try Self.right(measured(areSound: false), along: along).allSatisfy { $0.standing == .estimated })
    }

    /// Other tarmac beside the road for as long, but for a piece in the middle where the photo has the road's own edge and
    /// the laps ran along it: two ways of telling, though the road looks narrow there beside the rest. The edge goes by
    /// way of it, and is not left out with nothing to go by for the whole length.
    @Test func aLongStretchInDoubtGoesByWhereThePhotoAndTheLapsAgree() throws {
        let long = 170.0...550.0
        let clear = 330.0...390.0
        let circuit = PaintedCircuit(
            halfWidth: { _ in 6 },
            paint: { along, right, colour in
                long.contains(along) && !clear.contains(along) && right > 0 && right < 17
                    ? PaintedCircuit.tarmac : colour
            })
        // The laps keep away from the edge, so that they bear nothing out by themselves.
        #expect(try Self.right(Self.measured(circuit), along: 340...380).allSatisfy { $0.standing == .estimated })
        let laps = Self.profiles(circuit, laps: 4, wide: 4, through: 340...380)
        let edges = try Self.measured(circuit, others: laps)
        #expect(edges.right.allSatisfy { $0.standing != .estimated })
        // Still to check, and at the road's edge from its middle.
        for (point, place) in zip(edges.line.points, edges.right) {
            let from = PaintedCircuit.whereabouts(of: point)
            guard (340...380).contains(from.along) else { continue }
            #expect(place.standing == .uncertain && abs(from.right + place.offset - 6) < 1, "\(from.along): \(place)")
        }
        #expect(edges.edges(source: .init(kind: .aerialPhoto))?.isPartUnmeasured == false)
        // Laps that do not know where they went agree with nothing.
        let poor = try Self.measured(circuit, others: laps, areSound: false)
        #expect(poor.right.contains { $0.standing == .estimated })
    }

    // MARK: - Laps that say nothing

    @Test func oneLapOffTheRoadMovesNothing() throws {
        let circuit = PaintedCircuit()
        let edges = try Self.measured(circuit, others: [try #require(Self.profiles(circuit, laps: 1, wide: 12).first)])
        #expect(edges.right == (try Self.measured(circuit)).right)
    }

    /// Among many laps two that left the road at one place are no more than one is among a few.
    @Test func amongManyLapsItTakesMoreThanTwo() throws {
        let circuit = PaintedCircuit()
        let usual = Array(repeating: PaintedCircuit.profiles(of: circuit.session()), count: 7).flatMap(\.self)
        let off = Self.profiles(circuit, laps: 3, wide: 12)
        let settled = try Self.measured(circuit)
        #expect(try Self.measured(circuit, others: usual + off.prefix(2)).right == settled.right)
        #expect(try Self.measured(circuit, others: usual + off).right != settled.right)
        // Laps of somewhere else, which cannot be laid on the line, are not among the many.
        let elsewhere = PaintedCircuit(gpsError: SIMD2(5_000, 0))
        let others = Array(repeating: PaintedCircuit.profiles(of: elsewhere.session()), count: 7).flatMap(\.self)
        #expect(try Self.measured(circuit, others: others + off.prefix(2)).right != settled.right)
    }

    /// With the GPS poor in every session the photo is believed as it was before, and an edge that stands where it does
    /// only because of the laps is never sure for it.
    @Test func lapsWithPoorGPSMakeNothingSure() throws {
        let clear = PaintedCircuit()
        let believed = try Self.measured(clear, others: Self.profiles(clear, wide: 9), areSound: false)
        #expect(believed.right == (try Self.measured(clear)).right)
        // Held at the laps, which is about where the photo has it: two ways of telling, when the laps can.
        #expect(try Self.heldAtTheLaps(areSound: true) == .init(offset: 9.5, standing: .known))
        #expect(try Self.heldAtTheLaps(areSound: false) == .init(offset: 9.5, standing: .uncertain))
    }

    /// The right edge in the middle of 80 m where the photo has it 4 m further out than either side of there, and the
    /// laps went half a metre less far than that.
    static func heldAtTheLaps(areSound: Bool) throws -> EdgeOffsets.Place {
        let count = 180
        let bulge = 40..<60
        let points = (0..<count).map { PaintedCircuit.point(at: Double($0) * 4, right: 0) }
        let line = EdgeLine(
            plane: PaintedCircuit.plane, points: points, step: 4,
            driven: (0..<count).map { .init(left: 3, right: bulge.contains($0) ? 9.5 : 3) })
        func side(_ offset: (Int) -> Double) -> EdgeSearch.Side {
            .init(
                offsets: (0..<count).map(offset), certainty: Array(repeating: 1, count: count),
                isAtReach: Array(repeating: false, count: count))
        }
        var road = MeasuredRoad(
            line: line, left: side { _ in 6 }, right: side { bulge.contains($0) ? 10 : 6 }, lapsAreSound: areSound,
            options: .init())
        road.findDetours()
        road.findEdgesInsideTheLaps()
        road.holdInUncertainStretches()
        return road.offsets().right[50]
    }
}
