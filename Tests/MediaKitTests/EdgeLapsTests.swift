import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Which laps of the sessions at a circuit say where the car went (#956): not those through the pits, and none in place
/// of a file that could not be read.
@Suite("The laps edges are measured from (#956)")
struct EdgeLapsTests {
    /// Out of a pit lane 16 m to the right of the road, onto it over the first 80 m.
    static func session(_ circuit: PaintedCircuit, laps: Int = 5) -> TelemetrySession {
        circuit.session(laps: laps, spread: 2, odd: [1: .init(right: { $0 < 80 ? 16 * (1 - $0 / 80) : 0 })])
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
        let laps = try #require(EdgeMeasurement.Laps.read(try Self.sessions(4)) { _ in Self.session(circuit) }.laps)
            .get()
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

    /// A pit lane that passes the timing line, 16 m to the right of the road for 120 m either side of it: the third lap
    /// ends in it and the fourth begins in it, at a third of the pace, each a complete lap after a complete one.
    static func pitting(_ circuit: PaintedCircuit) -> TelemetrySession {
        func lane(_ toTheLine: Double) -> PaintedCircuit.OddLap {
            // Up to speed, and across to the road, over 60 m more.
            func away(_ along: Double) -> Double { abs(along - toTheLine) }
            return .init(
                right: { 16 * min(max((180 - away($0)) / 60, 0), 1) }, pace: { away($0) < 120 ? 0.35 : 1 })
        }
        return circuit.session(
            laps: 7, spread: 2, odd: [3: lane(PaintedCircuit.length), 4: lane(0)])
    }

    @Test func lapsThroughAPitLaneOnTheTimingLineDoNotCount() throws {
        let circuit = PaintedCircuit()
        let (pixels, extent) = try circuit.picture()
        func measured(_ options: EdgeMeasurement.Options) throws -> (laps: Int, edges: EdgeOffsets) {
            let laps = try #require(
                EdgeMeasurement.Laps.read(try Self.sessions(3), options: options) { _ in Self.pitting(circuit) }.laps
            ).get()
            let edges = EdgeMeasurement.offsets(on: pixels, covering: extent, along: laps, options: options)
            return (laps.driven.count, try edges.get())
        }
        let (count, edges) = try measured(.init())
        #expect(count == 12, "the second, fifth, sixth and seventh lap of each")
        let found = EdgeMeasurementTests.compare(edges, with: circuit)
        #expect(found.allSatisfy { $0.standing == .known })
        #expect(EdgeMeasurementTests.worst(found) < EdgeMeasurementTests.near)
        // Believed, they make road of it.
        var trusting = EdgeMeasurement.Options()
        trusting.pitPace = 0
        let (every, moved) = try measured(trusting)
        #expect(every == 18 && moved.right.contains { $0.standing == .uncertain && $0.offset > 12 })
    }

    /// Held up for a while, or a lap to cool down, is still a lap of the road.
    @Test func aSlowLapCounts() throws {
        let slow = PaintedCircuit.OddLap(right: { _ in 0 }, pace: { $0 > 200 && $0 < 400 ? 0.6 : 0.8 })
        let session = PaintedCircuit().session(odd: [3: slow])
        #expect(try #require(EdgeMeasurement.Laps(of: session)).driven.count == 5)
    }

    /// Out of the pits and once round: one flying lap says nothing by itself, so both complete laps do, as they did.
    @Test func aShortSessionStillHoldsTheEdgeAtItsLaps() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 70 && along < 150 && right > 0 && right < 17 ? PaintedCircuit.tarmac : colour
        })
        let session = circuit.session(laps: 2, spread: 0.5, about: EdgesInsideLapsTests.running(9))
        let laps = try #require(EdgeMeasurement.Laps(of: session))
        #expect(laps.driven.count == 2)
        let (pixels, extent) = try circuit.picture()
        let edges = try EdgeMeasurement.offsets(on: pixels, covering: extent, along: laps).get()
        #expect(edges.line.driven.allSatisfy { $0 != nil })
        #expect(zip(edges.right, edges.line.driven).allSatisfy { $0.standing == .known || $0.offset >= $1?.right ?? 0 })
    }

    @Test func aSessionWithNoFlyingLapCountsOnlyByItself() throws {
        let circuit = PaintedCircuit()
        let lone = try #require(EdgeMeasurement.Laps(of: Self.session(circuit, laps: 1)))
        #expect(lone.driven.count == 1 && lone.driven.count == lone.all.count)
        let sessions = try Self.sessions(4)
        /// The best lap's session with `first` laps and the others with `rest`.
        func laps(_ first: Int, _ rest: Int) throws -> EdgeMeasurement.Laps {
            try #require(
                EdgeMeasurement.Laps.read(sessions) { entry in
                    Self.session(circuit, laps: entry.id == sessions.reference.id ? first : rest)
                }.laps
            ).get()
        }
        let mixed = try laps(1, 3)
        #expect(mixed.all.count == 1 && mixed.driven.count == 6, "the others' flying laps and nobody's out-lap")
        #expect(try laps(1, 1).driven.count == 1, "nor do four lone out-laps agree with each other")
        #expect(try laps(2, 1).driven.count == 2, "one flying lap in all: the complete ones of that session")
    }

    // MARK: - Files that cannot be read

    @Test func withoutTheBestLapsFileNothingIsMeasured() throws {
        let circuit = PaintedCircuit()
        let sessions = try Self.sessions(3)
        var asked: [UUID] = []
        let away = EdgeMeasurement.Laps.read(sessions) { entry in
            asked.append(entry.id)
            return entry.id == sessions.reference.id ? nil : Self.session(circuit)
        }
        #expect(away.laps == nil && !away.isWhole && asked == [sessions.reference.id])
        asked = []
        let whole = EdgeMeasurement.Laps.read(sessions) { entry in
            asked.append(entry.id)
            return Self.session(circuit)
        }
        #expect(try whole.laps?.get().driven.count == 12 && whole.isWhole)
        #expect(asked.count == 3 && Set(asked).count == 3, "each once")
    }

    /// Another's file away: measured with what there is, and what it could not give is asked again when it is back.
    @Test func aReadingThatMissedAFileIsSettledOnlyWhileItIsAway() throws {
        let circuit = PaintedCircuit()
        let entries = (0..<3).map { index in
            EdgeMeasurementPlanTests.entry(
                EdgeMeasurementPlanTests.sonoma, added: Double(index), best: 100 + Double(index))
        }
        let due = try #require(try EdgeMeasurementPlanTests.due(entries).first)
        let part = EdgeMeasurement.Laps.read(due.sessions) { $0.id == entries[1].id ? nil : Self.session(circuit) }
        #expect(try part.laps?.get().driven.count == 8 && !part.isWhole)
        #expect(due.note(of: .unclear, from: part)?.missing == [.init(session: entries[1].id, tried: nil)])
        #expect(due.note(of: .unclear, from: part) { _ in .init() } == nil, "it is there, and cannot be read yet")
        let whole = EdgeMeasurement.Laps.read(due.sessions) { _ in Self.session(circuit) }
        #expect(
            due.note(of: .unclear, from: whole)
                == EdgeNote(session: entries[2].id, picture: "a.jpg", refusal: .unclear))
    }

    /// Read, and with nothing to measure along, which stays so: the next best is.
    @Test func aBestSessionWithNoLapToMeasureAlongIsPassedOver() throws {
        let circuit = PaintedCircuit()
        let sessions = try Self.sessions(3)
        let empty = TelemetrySession(info: Self.session(circuit).info, channels: [], laps: [])
        let next = EdgeMeasurement.Laps.read(sessions) { entry in
            entry.id == sessions.reference.id ? empty : Self.session(circuit)
        }
        #expect(try next.laps?.get().driven.count == 8 && next.isWhole)
        guard case .failure(.noLap)? = EdgeMeasurement.Laps.read(sessions, load: { _ in empty }).laps else {
            Issue.record("sessions with no lap are refused")
            return
        }
        let poor = EdgeMeasurement.Laps.read(try Self.sessions(1, areSound: false)) { _ in Self.session(circuit) }
        #expect(try poor.laps?.get().areSound == false)
    }
}
