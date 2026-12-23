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
    static func profiles(_ circuit: PaintedCircuit, laps: Int = 2, wide metres: Double) -> [LapProfile] {
        PaintedCircuit.profiles(of: circuit.session(laps: laps, spread: 0.5, about: running(metres)))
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

    // MARK: - The laps of several sessions

    /// Out of a pit lane 16 m to the right of the road, onto it over the first 80 m.
    static func session(_ circuit: PaintedCircuit, laps: Int = 5) -> TelemetrySession {
        circuit.session(laps: laps, spread: 2, outLap: { $0 < 80 ? 16 * (1 - $0 / 80) : 0 })
    }

    static func sessions(_ count: Int, areSound: Bool = true) throws -> EdgeMeasurementPlan.Sessions {
        let entries = (0..<count).map { index in
            EdgeMeasurementPlanTests.entry(
                EdgeMeasurementPlanTests.sonoma, added: Double(index), best: 100 + Double(index))
        }
        var sessions = try #require(
            EdgeMeasurementPlan.sessions(at: EdgeMeasurementPlanTests.sonoma, in: entries))
        sessions.areSound = areSound
        return sessions
    }

    /// Each session's first lap leaves the pits, and they all agree along the way out. The edge by start and finish
    /// neither moves nor is in doubt for them.
    @Test func outLapsThatAgreeDoNotMakeRoadOfThePitExit() throws {
        let circuit = PaintedCircuit()
        let (pixels, extent) = try circuit.picture()
        let laps = try #require(EdgeMeasurement.Laps.read(try Self.sessions(4)) { _ in Self.session(circuit) }).get()
        #expect(laps.all.count == 5 && laps.driven.count == 16)
        let edges = try EdgeMeasurement.offsets(on: pixels, covering: extent, along: laps).get()
        let found = EdgeMeasurementTests.compare(edges, with: circuit)
        #expect(found.allSatisfy { $0.standing == .known })
        #expect(EdgeMeasurementTests.worst(found) < EdgeMeasurementTests.near)
        // Counted, they would have been road.
        let every = PaintedCircuit.profiles(of: Self.session(circuit))
        let counted = EdgeMeasurement.Laps(
            reference: laps.reference, all: laps.all, driven: Array(repeating: every, count: 4).flatMap(\.self))
        let moved = try EdgeMeasurement.offsets(on: pixels, covering: extent, along: counted).get()
        #expect(moved.right.contains { $0.standing == .uncertain && $0.offset > 12 })
    }

    /// Two complete laps and the way in and out of them would be one flying lap; a lone out-lap is none.
    @Test func aSessionWithNoFlyingLapCountsOnlyByItself() throws {
        let circuit = PaintedCircuit()
        let lone = try #require(EdgeMeasurement.Laps(of: Self.session(circuit, laps: 1)))
        #expect(lone.driven.count == 1 && lone.driven.count == lone.all.count)
        let sessions = try Self.sessions(4)
        let mixed = try #require(
            EdgeMeasurement.Laps.read(sessions) { entry in
                Self.session(circuit, laps: entry.id == sessions.reference.id ? 1 : 3)
            }
        ).get()
        #expect(mixed.all.count == 1 && mixed.driven.count == 6, "the others' flying laps and nobody's out-lap")
        let none = try #require(EdgeMeasurement.Laps.read(sessions) { _ in Self.session(circuit, laps: 1) }).get()
        #expect(none.driven.count == 1, "nor do four lone out-laps agree with each other")
    }

    @Test func eachFileIsReadOnceAndAMissingOneIsPassedOver() throws {
        let circuit = PaintedCircuit()
        let sessions = try Self.sessions(3)
        var asked: [UUID] = []
        let laps = EdgeMeasurement.Laps.read(sessions) { entry in
            asked.append(entry.id)
            return entry.id == sessions.reference.id ? nil : Self.session(circuit)
        }
        #expect(asked.count == 3 && Set(asked).count == 3)
        #expect(try laps?.get().driven.count == 8, "measured along the next best")
        #expect(EdgeMeasurement.Laps.read(sessions) { _ in nil } == nil, "to be tried again when there is a file")
        let empty = TelemetrySession(info: Self.session(circuit).info, channels: [], laps: [])
        guard case .failure(.noLap)? = EdgeMeasurement.Laps.read(sessions, load: { _ in empty }) else {
            Issue.record("a session with no lap is refused")
            return
        }
        let poor = try #require(
            EdgeMeasurement.Laps.read(try Self.sessions(1, areSound: false)) { _ in Self.session(circuit) }
        ).get()
        #expect(!poor.areSound)
    }
}
