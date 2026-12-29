import Foundation
import Testing

@testable import TelemetryKit

/// #936: a logger's file just added is lined up without asking only where the match leaves no doubt. The revs here are
/// invented: laps of one circuit, each a little different, as a driver's are.
@Suite("Lining a file up without being asked (#936)")
struct UnaskedAlignmentTests {
    /// A repeatable 0…1, from a seed and a number.
    static func random(_ seed: Int, _ index: Int) -> Double {
        let x = sin(Double(seed) * 127.1 + Double(index) * 311.7) * 43758.5453
        return x - x.rounded(.down)
    }

    /// Where a session's laps begin: each a little longer or shorter than the last, as nobody drives two alike.
    static func laps(_ seed: Int) -> [Double] {
        (0..<14).reduce(into: [0]) { $0.append(($0.last ?? 0) + 92 + 3 * (random(seed + 9, $1) - 0.5)) }
    }

    /// The revs at `t` of a session whose laps are `seed`'s: a circuit of twelve corners, each taken a little sooner or
    /// later and a little faster or slower every lap.
    static func revs(_ t: Double, laps: [Double], seed: Int) -> Double {
        let number = max(0, (laps.firstIndex { $0 > t } ?? laps.count - 1) - 1)
        let corners = 12
        let at = min(0.9999, (t - laps[number]) / (laps[number + 1] - laps[number])) * Double(corners)
        let corner = Int(at)
        let index = number * corners + corner
        let through = at - Double(corner)
        let turn = 0.25 + 0.5 * random(1, corner) + 0.12 * (random(seed, index) - 0.5)
        let low = 3000 + 1500 * random(2, corner) + 500 * (random(seed + 1, index) - 0.5)
        let high = 6300 + 500 * random(3, corner) + 300 * (random(seed + 2, index) - 0.5)
        return through < turn
            ? high - (high - low) * (through / turn) : low + (high - low) * ((through - turn) / (1 - turn))
    }

    static func session(
        _ role: ChannelRole = .rpm, from start: Double, seconds: Double, seed: Int, rate: Double = 10, noise: Int = 0
    ) -> TelemetrySession {
        let count = Int(seconds * rate)
        let times = (0..<count).map { Double($0) / rate }
        let laps = laps(seed)
        let values = times.enumerated().map { index, time in
            revs(start + time, laps: laps, seed: seed) + (noise == 0 ? 0 : 160 * (random(noise, index) - 0.5))
        }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [Channel(role: role, name: "revs", unit: .rpm, times: times, values: values)]
        )
    }

    static func unasked(_ other: TelemetrySession, _ reference: TelemetrySession) throws -> DataAlignment.Result {
        try #require(DataAlignment.alignUnasked(other, to: reference, by: .rpm))
    }

    @Test func theSameDriveIsLinedUp() throws {
        let own = Self.session(from: 0, seconds: 300, seed: 5, noise: 11)
        // Switched on later and off sooner, sampled at another rate, each with its own noise.
        let result = try Self.unasked(Self.session(from: 60, seconds: 200, seed: 5, rate: 20, noise: 23), own)
        #expect(result.passes() && abs(result.offset - 60) < 0.2, "\(result)")
    }

    @Test(arguments: [41, 51]) func anotherSessionAtTheCircuitIsNot(seed: Int) throws {
        let own = Self.session(from: 0, seconds: 300, seed: 5, noise: 11)
        let other = Self.session(from: 0, seconds: 280, seed: seed, rate: 20, noise: 23)
        let result = try Self.unasked(other, own)
        #expect(!result.passes(), "\(result)")
        // What the test of the score is there for: chosen by the driver, this is a match.
        #expect(result.isConfident, "\(result)")
    }

    /// The end of one drive is not the other's start, however well half a minute of it reads.
    @Test func aStretchAtTheEdgeIsNotEnough() throws {
        let own = Self.session(from: 0, seconds: 300, seed: 5)
        let other = Self.session(from: 260, seconds: 300, seed: 5)
        let asked = try #require(DataAlignment.align(other, to: own, by: .rpm))
        #expect(asked.isConfident && abs(asked.offset - 260) < 0.2, "\(asked)")
        #expect(try !Self.unasked(other, own).passes())
    }

    @Test func onlyAChannelThatMeansTheSameInAnyLoggerIsTried() {
        #expect(DataAlignment.unaskedRole(among: [.speed, .throttle, .aux("Boost")]) == .speed)
        #expect(DataAlignment.unaskedRole(among: [.coolantTemperature, .aux("Boost")]) == nil)
        #expect(DataAlignment.unaskedRole(among: []) == nil)
    }
}
