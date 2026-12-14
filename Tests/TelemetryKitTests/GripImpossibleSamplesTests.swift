import Foundation
import Testing

@testable import TelemetryKit

/// #859: a short run of samples no car makes, in a file whose G is right in shape, set a session's
/// reach, and the most one session showed set the top of the car's range for all of them.
@Suite("Grip from samples no car makes (#859)")
struct GripImpossibleSamplesTests {
    typealias Mapping = CoachingGapAndGTests.Mapping

    /// The GPS's own G, recorded as it is: an honest logger.
    static let honest: Mapping = { long, lat, _ in (longitudinal: long, lateral: lat) }

    /// An honest logger but for `seconds` of lap 2, where it reads `g` along the car.
    static func spiked(seconds: Double = 1.5, g: Double = -2.5) -> Mapping {
        let from = (GripLearningTests.session.laps.first { $0.number == 2 }?.start ?? 0) + 10
        return { long, lat, time in
            time >= from && time < from + seconds ? (longitudinal: g, lateral: lat) : (longitudinal: long, lateral: lat)
        }
    }

    /// What a build before #859 learned: every sample, and a direction from eight of them.
    static var before: GripEnvelope.Options {
        var options = GripEnvelope.Options()
        options.minimumPerSector = 8
        options.sourceToleranceG = .infinity
        return options
    }

    static func close(_ one: GripEnvelope, _ other: GripEnvelope, within tolerance: Double) -> Bool {
        zip(one.reach, other.reach).allSatisfy { abs($0 - $1) <= tolerance }
    }

    // MARK: - A session's own reach

    @Test func aShortRunOfImpossibleSamplesDoesNotSetTheReach() throws {
        let session = try CoachingGapAndGTests.mapped(Self.spiked())
        let lap = try #require(session.laps.first { $0.number == 2 })
        let profile = try #require(LapProfile(lap: lap, in: session))
        let check = try #require(GChannelCheck(profile))
        #expect(check.followsCar, "its shape is right, so the check passes it")

        let honest = try #require(GripEnvelope.measure(try CoachingGapAndGTests.mapped(Self.honest)))
        let learned = try #require(GripEnvelope.measure(session))
        #expect(Self.close(learned, honest, within: 0.05), "\(learned.reach) against \(honest.reach)")
        let unfiltered = try #require(
            GripEnvelope.measure(laps: GripEnvelope.lapsReadForGrip(of: session), options: Self.before))
        #expect(unfiltered.braking > honest.braking + 0.3, "before #859 the run set the braking reach")
    }

    /// The GPS's G is checked by the logger's own where some lap shows the logger's is the car's:
    /// a lap with swapped axes is read from the GPS, and its size still agrees with the logger's.
    @Test func eachSourceChecksTheOther() throws {
        let partly = try CoachingGapAndGTests.mapped(
            GripLearningTests.onLaps([1], CoachingGapAndGTests.swapped, else: Self.honest))
        let laps = GripEnvelope.lapsReadForGrip(of: partly)
        #expect(laps.allSatisfy { $0.other != nil }, "recorded laps checked by the GPS, the GPS lap by the logger")

        // A run of impossible G on a lap read from the GPS is left out by the logger's G.
        let first = try #require(laps.first)
        var longitudinal = try #require(first.profile.channels[.longitudinalG])
        for index in 200..<215 { longitudinal[index] = -3 }
        var channels = first.profile.channels
        channels[.longitudinalG] = longitudinal
        let glitched = GripEnvelope.GripLap(
            profile: LapProfile(first.profile, channels: channels, sources: first.profile.sources), other: first.other)
        let honest = try #require(GripEnvelope.measure(laps: laps))
        let learned = try #require(GripEnvelope.measure(laps: [glitched] + laps.dropFirst()))
        #expect(Self.close(learned, honest, within: 0.05), "\(learned.reach) against \(honest.reach)")
    }

    /// A logger channel that follows the car on no lap may be another quantity altogether: it
    /// checks nothing, and the session learns what the GPS says, as one that records no G does.
    @Test func gThatFollowsTheCarOnNoLapChecksNothing() throws {
        let unrelated = try CoachingGapAndGTests.mapped(CoachingGapAndGTests.unrelated)
        #expect(GripEnvelope.lapsReadForGrip(of: unrelated).allSatisfy { $0.other == nil })
        #expect(GripEnvelope.measure(unrelated) == GripEnvelope.measure(GripLearningTests.session))
    }

    @Test func theToleranceIsAnOption() throws {
        let session = try CoachingGapAndGTests.mapped(Self.spiked())
        var lenient = GripEnvelope.Options()
        lenient.sourceToleranceG = 10
        let honest = try #require(GripEnvelope.measure(try CoachingGapAndGTests.mapped(Self.honest)))
        let learned = try #require(GripEnvelope.measure(session, options: lenient))
        #expect(learned.braking > honest.braking + 0.3)
    }

    @Test func aHandfulOfSamplesWhereTheLapsSeldomGoDoNotSetTheReach() throws {
        // A lap that never accelerates hard and turns, but for ten samples no car makes.
        let seldom = 6
        var points = GripTests.ellipse(braking: 1, accelerating: 1, cornering: 1).filter { point in
            Int(GripEnvelope.sector(lateral: point.lateral, longitudinal: point.longitudinal).rounded())
                % GripEnvelope.directions != seldom
        }
        let angle = Double(seldom) / Double(GripEnvelope.directions) * 2 * .pi
        points += Array(repeating: (lateral: 2.5 * sin(angle), longitudinal: -2.5 * cos(angle)), count: 10)
        let options = GripEnvelope.Options()
        let learned = try #require(GripEnvelope.measure(points, minimumPerSector: options.minimumPerSector))
        #expect(learned.reach[seldom] < 1.1, "its neighbours' reach")
        let before = try #require(GripEnvelope.measure(points, minimumPerSector: 8))
        #expect(before.reach[seldom] > 2)
    }

    // MARK: - A car's range

    /// What `range(of:)` gave before #859: the median each way, and the most.
    static func rangeBefore(_ envelopes: [GripEnvelope]) -> (typical: GripEnvelope, best: GripEnvelope) {
        let typical = (0..<GripEnvelope.directions).map { index -> Double in
            let values = envelopes.map { $0.reach[index] }.sorted()
            return values[values.count / 2]
        }
        let best = (0..<GripEnvelope.directions).map { index in envelopes.map { $0.reach[index] }.max() ?? 0 }
        return (GripEnvelope(reach: typical), GripEnvelope(reach: best))
    }

    static func shape(braking: Double, accelerating: Double, cornering: Double) throws -> GripEnvelope {
        try #require(
            GripEnvelope.measure(GripTests.ellipse(braking: braking, accelerating: accelerating, cornering: cornering)))
    }

    @Test func oneSessionFarAboveTheRestDoesNotSetTheTop() throws {
        let honest = [
            try Self.shape(braking: 1.0, accelerating: 0.5, cornering: 0.95),
            try Self.shape(braking: 1.1, accelerating: 0.55, cornering: 1.0),
            try Self.shape(braking: 1.05, accelerating: 0.5, cornering: 1.05),
        ]
        let impossible = try Self.shape(braking: 2.6, accelerating: 1.6, cornering: 2.9)
        let range = try #require(GripEnvelope.range(of: honest + [impossible]))
        let without = try #require(GripEnvelope.range(of: honest))
        #expect(Self.close(range.best, without.best, within: 1e-9), "the impossible session moves nothing")
        #expect(zip(range.typical.reach, range.best.reach).allSatisfy { $0 <= $1 })
    }

    @Test func twoHonestSessionsGiveTheRangeTheyGave() throws {
        let one = try Self.shape(braking: 1.0, accelerating: 0.5, cornering: 0.95)
        let other = try Self.shape(braking: 1.1, accelerating: 0.55, cornering: 1.05)
        let third = try Self.shape(braking: 1.05, accelerating: 0.5, cornering: 1)
        for sessions in [[one, other], [other, one], [one, other, third]] {
            let range = try #require(GripEnvelope.range(of: sessions))
            let before = Self.rangeBefore(sessions)
            #expect(range.best == before.best && range.typical == before.typical)
        }
    }

    @Test func oneSessionIsItsOwnRange() throws {
        let one = try Self.shape(braking: 1.0, accelerating: 0.5, cornering: 0.95)
        let range = try #require(GripEnvelope.range(of: [one]))
        #expect(range.best == one && range.typical == one)
    }

    /// Two sessions far apart: neither is believed alone, and the best is what both reached.
    @Test func twoSessionsFarApartGiveWhatBothReached() throws {
        let range = try #require(GripEnvelope.range(of: [GripEnvelope(circle: 1), GripEnvelope(circle: 3)]))
        #expect(range.best.peak == 1 && range.typical.peak == 1)
        let lenient = try #require(
            GripEnvelope.range(of: [GripEnvelope(circle: 1), GripEnvelope(circle: 3)], agreement: 2.5))
        #expect(lenient.best.peak == 3, "the agreement is a parameter")
    }
}
