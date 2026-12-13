import Foundation
import Testing

@testable import TelemetryKit

/// Two long logs of the same laps, each with noise of its own (#842): the search tries every
/// placement sharing 20 s, and a short one at the edge — where the laps repeat and the noise
/// counts for more — must not beat the true placement.
@Suite("Lining up long logs of repeating laps (#842)")
struct DataAlignmentLapTests {
    /// SplitMix64: the same numbers on every run and every machine.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func gaussian() -> Double {
            let u = Double.random(in: Double.ulpOfOne..<1, using: &self)
            let v = Double.random(in: 0..<1, using: &self)
            return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }

    static let lap = 90.0

    /// Revs over a 90 s lap — the same corners every lap, twenty harmonics down to 4.5 s — and as
    /// much again that differs from lap to lap, as a driver never drives two alike: fifteen swings
    /// of 3 s to 36 s unrelated to the lap's length. A placement a whole lap away scores about 0.7.
    static func revs(_ t: Double) -> Double {
        var value = 5_000.0
        for k in 1...20 {
            let amplitude = 1_400 / Double(k).squareRoot()
            value += amplitude * sin(2 * .pi * Double(k) * t / lap + 1.7 * Double(k * k))
        }
        for j in 0..<15 {
            let period = 3.1 * pow(1.19, Double(j))
            value += 440 * sin(t / period + 0.9 * Double(j * j + 1))
        }
        return value
    }

    /// `seconds` of revs from `start` of the session, sampled every `step`, with noise of its own.
    static func recording(from start: Double, seconds: Double, step: Double, noise: Double, seed: UInt64)
        -> TelemetrySession
    {
        var random = Seeded(state: seed)
        let times = Array(stride(from: 0, to: seconds, by: step))
        let values = times.map { revs(start + $0) + noise * random.gaussian() }
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [RawColumn(name: "rpm", unit: .rpm, suggestedRole: .rpm, values: values)])
        return SessionBuilder.build(table)
    }

    /// Noise levels that put the true placement's score near 0.95, 0.9 and 0.85.
    static let noises = [500.0, 750.0, 950.0]
    static let seeds: [UInt64] = [7, 1_234, 99_991]

    /// Fifteen minutes from one logger, ten from the other lying wholly inside it. With the raw
    /// correlation, 4 of these 9 chose a placement eight laps away sharing 53 s, at a score of
    /// 0.85–0.90 that was trusted on its own.
    @Test(arguments: noises, seeds)
    func aLogWhollyInsideTheOtherFindsItsTruePlacement(noise: Double, seed: UInt64) throws {
        let reference = Self.recording(from: 0, seconds: 900, step: 0.1, noise: noise, seed: seed)
        let other = Self.recording(from: 173.4, seconds: 600, step: 0.05, noise: noise, seed: seed &+ 1_000)
        let result = try #require(DataAlignment.align(other, to: reference))
        #expect(
            abs(result.offset - 173.4) < 0.15, "found \(result.offset) s at \(result.score) over \(result.overlap) s")
        #expect(result.overlap > 590)
        #expect(result.isConfident)
    }

    /// The truth is a partial overlap: the other log starts near the end of a ten-minute reference
    /// and runs on, sharing two minutes — or one. Noise on a minute moves the peak a few samples
    /// (with none it lands exactly), so the true placement is the one within 0.35 s; the wrong ones
    /// are a lap or more away.
    @Test(arguments: noises, seeds)
    func aPartialOverlapOfAMinuteOrTwoFindsItsTruePlacement(noise: Double, seed: UInt64) throws {
        let reference = Self.recording(from: 0, seconds: 600, step: 0.1, noise: noise, seed: seed)
        for shared in [120.0, 60.0] {
            let start = 600 - shared
            let other = Self.recording(from: start, seconds: 360, step: 0.05, noise: noise, seed: seed &+ 2_000)
            let result = try #require(DataAlignment.align(other, to: reference))
            #expect(
                abs(result.offset - start) < 0.35,
                "sharing \(shared) s: found \(result.offset) s at \(result.score) over \(result.overlap) s")
        }
    }

    /// The same logs weighed by raw correlation, as motion sync weighs them, still choose as before:
    /// the ranking is Line Up's, not `SignalCorrelation`'s default.
    @Test func motionSyncsRankingIsUnchanged() {
        #expect(DataAlignment.defaultRanking != .correlation)
        let r = 0.93
        #expect(SignalCorrelation.rank(r, samples: 200, rate: 10, by: .correlation) == r)
    }
}
