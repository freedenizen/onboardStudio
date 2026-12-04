import Foundation
import Testing

@testable import TelemetryKit

/// #794: once a driver adds or moves a turn, the circuit's list of turns is what every lap is
/// measured by — a turn detection missed is measured like any corner, and a kink a lap happens to
/// find is not a turn.
@Suite("Turns set by hand")
struct HandSetTurnsTests {
    /// The stadium circuit, five laps, every one with the sidestep on the start straight, so every
    /// lap finds a kink there that the circuit does not call a turn.
    static func session(laps: Int = 5, startOffset: Double = 0) -> TelemetrySession {
        SyntheticTrack.session(laps: laps, startOffset: startOffset, jog: { _ in 8 })
    }

    /// The two bends as turns, pinned where the first lap found them; the kink left out.
    static func bends(of session: TelemetrySession) throws -> [TurnName] {
        let found = CornerDetector.corners(of: session.laps[0], in: session)
        let g = SyntheticTrack.geometry()
        let bends = found.filter { g.firstBend.contains($0.apexDistance) || g.secondBend.contains($0.apexDistance) }
        try #require(bends.count == 2)
        return try bends.enumerated().map { try #require(TurnName(label: "T\($0.offset + 1)", corner: $0.element)) }
    }

    static func path(_ session: TelemetrySession, lap: Int = 0) throws -> CornerDetector.Path {
        try #require(CornerDetector.Path(lap: session.laps[lap], session: session, step: 5))
    }

    @Test func theKinkIsFoundUntilTheTurnsAreSet() throws {
        // The fixture: every lap finds the kink, so agreement keeps it.
        var session = Self.session()
        #expect(session.agreedCorners(of: session.laps[0]).count == 3)
        // Names alone change nothing found (#548).
        session.turnNames = try Self.bends(of: session)
        #expect(session.agreedCorners(of: session.laps[0]).count == 3)
    }

    @Test func turnsSetByHandAreTheTurnsOnEveryLap() throws {
        var session = Self.session()
        let bends = try Self.bends(of: session)
        session.turnNames = bends
        session.turnsSetByHand = true
        let g = SyntheticTrack.geometry()
        for lap in session.laps {
            let turns = session.agreedCorners(of: lap)
            #expect(turns.count == 2, "lap \(lap.number)")
            #expect(turns.first.map { g.firstBend.contains($0.apexDistance) } == true)
            #expect(turns.last.map { g.secondBend.contains($0.apexDistance) } == true)
            #expect(turns.allSatisfy { $0.turnsRight && $0.headingChangeDegrees > 150 })
        }
        // Named by the list, every one of them.
        let names = session.cornerNames(for: session.agreedCorners(of: session.laps[2]))
        #expect(names.map(\.label) == ["T1", "T2"])
        #expect(names.allSatisfy { $0.source == .named })
        // What the laps find on their own is still there to show beside them.
        let profile = try #require(LapProfile(lap: session.laps[0], in: session))
        #expect(session.detectedCorners(of: profile).count == 3)
        #expect(session.agreedCorners(of: profile).count == 2)
    }

    @Test func aTurnAddedOnAStraightIsMeasuredOnEveryLap() throws {
        var session = Self.session(laps: 4)
        let g = SyntheticTrack.geometry()
        let path = try Self.path(session)
        let apex = Int((g.backStraightMidpoint / path.step).rounded())
        let added = HandSetTurns.turn(label: "2a", apex: apex, before: 30, after: 20, on: path)
        session.turnNames = try Self.bends(of: session) + [added]
        session.turnsSetByHand = true
        for lap in session.laps {
            let turns = session.agreedCorners(of: lap)
            #expect(turns.count == 3)
            let turn = try #require(turns.first { abs($0.apexDistance - g.backStraightMidpoint) < 6 })
            // Its entry and exit where the driver put them, in driving order.
            #expect(abs(turn.apexDistance - turn.startDistance - 30) <= 5)
            #expect(abs(turn.endDistance - turn.apexDistance - 20) <= 5)
            #expect(abs(turn.headingChangeDegrees) < 1, "a straight turns nowhere")
        }
        // Measured like any corner: a speed at it and a time through it.
        let profile = try #require(LapProfile(lap: session.laps[1], in: session))
        let corners = session.agreedCorners(of: profile)
        let metrics = CornerMetrics.measure(corners: corners, of: profile)
        #expect(metrics.count == 3)
        #expect(metrics.allSatisfy { $0.minimumSpeed > 20 && $0.timeInCorner > 1 })
        #expect(session.cornerNames(for: corners).map(\.label) == ["T1", "2a", "T2"])
    }

    @Test func aMovedTurnStaysWhereItWasPut() throws {
        var session = Self.session()
        let path = try Self.path(session)
        var turns = try Self.bends(of: session)
        let found = try #require(session.agreedCorners(of: session.laps[0]).first { $0.turnsRight })
        // Thirty metres on round the first bend, as long as it was.
        let reach = HandSetTurns.reach(of: turns[0])
        let moved = Int((found.apexDistance + 30) / path.step)
        turns[0] = HandSetTurns.turn(label: "T1", apex: moved, before: reach.before, after: reach.after, on: path)
        session.turnNames = turns
        session.turnsSetByHand = true
        for lap in session.laps {
            let first = try #require(session.agreedCorners(of: lap).first)
            #expect(abs(first.apexDistance - (found.apexDistance + 30)) <= 6, "lap \(lap.number)")
        }
    }

    @Test func aTurnOnTheLineWrapsIt() throws {
        // The first bend's apex on the start/finish line.
        let g = SyntheticTrack.geometry()
        var session = Self.session(laps: 3, startOffset: (g.firstBend.lowerBound + g.firstBend.upperBound) / 2)
        let path = try Self.path(session)
        session.turnNames = [HandSetTurns.turn(label: "1", apex: 0, before: 40, after: 40, on: path)]
        session.turnsSetByHand = true
        let turn = try #require(session.agreedCorners(of: session.laps[1]).first)
        #expect(turn.wrapsStartFinish)
        #expect(abs(turn.lengthMeters - 80) <= 10)
        #expect(turn.turnsRight)
    }

    @Test func aTurnTheLapDoesNotPassIsNotOnIt() throws {
        var session = Self.session(laps: 3)
        session.turnNames = [TurnName(label: "Elsewhere", latitude: 37.6, longitude: -122.1)]
        session.turnsSetByHand = true
        #expect(session.agreedCorners(of: session.laps[0]).isEmpty)
    }

    @Test func aTurnKeepsTheReachItWasSetWith() throws {
        let session = Self.session(laps: 3)
        let path = try Self.path(session)
        let turn = HandSetTurns.turn(label: "4", apex: 100, before: 35, after: 55, on: path)
        let reach = HandSetTurns.reach(of: turn)
        #expect(abs(reach.before - 35) < 6)
        #expect(abs(reach.after - 55) < 6)
        #expect(HandSetTurns.reach(of: TurnName(label: "x", latitude: 0, longitude: 0)).before == 40)
        // On the lap it was set on, its apex is exactly where it was put, whatever its reach.
        for apex in [100, 101, 102, 200] {
            let set = HandSetTurns.turn(label: "4", apex: apex, before: 35, after: 55, on: path)
            #expect(HandSetTurns.corner(for: set, on: path)?.apexDistance == path.distances[apex])
        }
    }

    @Test func aReferenceFromAnotherSessionHasTheCircuitsTurns() throws {
        // Coaching against a lap from another visit: the turns are the circuit's, so they are the
        // reference's too, not whatever its curvature finds.
        var session = Self.session(laps: 3)
        session.turnNames = try Self.bends(of: session)
        session.turnsSetByHand = true
        let reference = try #require(LapProfile(lap: Self.session(laps: 3).laps[1], in: Self.session(laps: 3)))
        let reading = CoachingAnalysis.ReferenceReading(
            profile: reference, phrase: "your best", sameSession: false, session: session)
        #expect(reading.corners.count == 2)
    }
}
