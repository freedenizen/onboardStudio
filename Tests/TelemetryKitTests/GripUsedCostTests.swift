import Foundation
import Testing

@testable import TelemetryKit

/// Every import builds the Grip Used channel, and since #828 that checks each lap's G against the
/// GPS. What that costs stays in proportion to the file: a damaged distance channel must not make
/// an import step through a lap metre by metre for ever (the fuzz suite's hang), and a long session
/// costs no more per lap than a short one.
@Suite("Grip Used costs what the file does (#828)")
struct GripUsedCostTests {
    /// `laps` laps of the synthetic circuit with G recorded the wrong way round, so the check fails
    /// and every lap is read again from the GPS: the most work the channel can be.
    static func swappedSession(laps: Int) throws -> TelemetrySession {
        // Slowing for each bend and gaining speed after, so the GPS shows braking as well as turning.
        let length = SyntheticTrack.geometry().lapLength
        let track = SyntheticTrack.session(laps: laps) { _, into in 0.8 + 0.2 * cos(4 * .pi * into / length) }
        return try CoachingGapAndGTests.mapped(CoachingGapAndGTests.swapped, in: track)
    }

    static func seconds(_ work: () -> Void) -> Double {
        let elapsed = ContinuousClock().measure(work)
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
    }

    /// 200 laps, about 240 km of 2 m grid points, every lap read from the GPS: within 10 seconds
    /// in a debug build, where it takes a fraction of that.
    @Test func manyLapsBuildGripUsedWithinTime() throws {
        let session = try Self.swappedSession(laps: 200)
        var channel: Channel?
        let elapsed = Self.seconds { channel = GripEnvelope.gripUsedChannel(of: session) }
        #expect(elapsed < 10, "\(elapsed) s")
        let gripUsed = try #require(channel)
        #expect(gripUsed.times.first ?? .nan <= session.laps[0].start + 1)
        #expect(gripUsed.times.last ?? .nan >= (session.laps[199].end ?? .infinity) - 1)
    }

    /// A distance channel that leaps by 10²⁰ m in a lap, as a corrupt number in a file can: Grip Used
    /// is still built, at once, with that lap's G as recorded rather than read from the GPS.
    @Test func aLapThatClaimsAnAbsurdDistanceIsNotStepped() throws {
        var session = try Self.swappedSession(laps: 3)
        let distance = try #require(session[.distance])
        let leap = try #require(session.laps[1].end).advanced(by: -10)
        session.add(
            Channel(
                role: .distance, name: distance.name, unit: distance.unit, times: distance.times,
                values: zip(distance.times, distance.values).map { $0 >= leap ? $1 + 1e20 : $1 }))

        #expect(LapProfile(lap: session.laps[1], in: session) == nil, "too long to grid")
        #expect(!GripEnvelope.isAffordableToCheck(session.laps[1], in: session))
        #expect(GripEnvelope.isAffordableToCheck(session.laps[0], in: session))

        var channel: Channel?
        let elapsed = Self.seconds { channel = GripEnvelope.gripUsedChannel(of: session) }
        #expect(elapsed < 2, "\(elapsed) s")
        #expect(channel != nil)

        // The first lap's swapped G is read again from the GPS; the leaping lap's is left as recorded.
        let lateral = try #require(session[.lateralG])
        let longitudinal = try #require(session[.longitudinalG])
        let recorded = zip(lateral.times, lateral.values).map { time, value in
            GripEnvelope.GSample(time: time, lateral: value, longitudinal: longitudinal.value(at: time) ?? 0)
        }
        var read = recorded
        GripEnvelope.readFromGPS(&read, in: session, options: .init())
        func changed(on lap: Lap) -> Bool {
            zip(recorded, read).contains { old, new in
                old.time > lap.start && old.time < (lap.end ?? lap.start)
                    && (old.lateral != new.lateral || old.longitudinal != new.longitudinal)
            }
        }
        #expect(changed(on: session.laps[0]))
        #expect(!changed(on: session.laps[1]))
    }

    /// A lap's grid has a ceiling whatever reads it, so Coaching and the Logbook cannot hang on such
    /// a file either.
    @Test func aWindowTooLongToGridIsRefused() throws {
        let channel = Channel(
            role: .distance, name: "d", unit: .meters, times: [0, 1, 2, 3], values: [0, 1, 2, 1e20])
        #expect(LapProfile.grid(window: .init(start: 0, end: 3), distance: channel, step: 2) == nil)
        let ordinary = Channel(
            role: .distance, name: "d", unit: .meters, times: [0, 1, 2, 3], values: [0, 100, 200, 300])
        #expect(LapProfile.grid(window: .init(start: 0, end: 3), distance: ordinary, step: 2)?.distances.count == 151)
    }
}
