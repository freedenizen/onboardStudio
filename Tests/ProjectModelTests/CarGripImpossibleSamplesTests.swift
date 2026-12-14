import Foundation
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #859: one file with a short run of impossible samples set the top of its car's range, and every
/// session of the car was read against it.
@Suite("A car's grip is not one file's impossible samples (#859)")
struct CarGripImpossibleSamplesTests {
    static func entry(_ hash: String, grip: Double) -> LogbookEntry { CarGripTests.entry(hash, grip: grip) }

    @Test func oneFileFarAboveTheRestDoesNotMoveTheCarsRange() throws {
        let today = Self.entry("a", grip: 1.0)
        let honest = [today, Self.entry("b", grip: 1.1), Self.entry("c", grip: 1.05)]
        let without = try #require(CarGrip.limit(for: today, among: honest))
        let with = try #require(CarGrip.limit(for: today, among: honest + [Self.entry("bad", grip: 3.1)]))
        #expect(with.best == without.best)
        #expect(abs(with.best.peak - 1.1) < 1e-9 && with.sessions == 4)
        #expect(with.typical.peak <= with.best.peak)
    }

    /// The limit two sessions gave before #859 — the median and the most — is the one they give now.
    @Test func twoHonestSessionsGiveTheRangeTheyGave() throws {
        let today = Self.entry("a", grip: 1.0)
        let limit = try #require(CarGrip.limit(for: today, among: [today, Self.entry("b", grip: 1.1)]))
        #expect(abs(limit.best.peak - 1.1) < 1e-9 && abs(limit.typical.peak - 1.1) < 1e-9)
        #expect(limit.summary == "1.10 G from 2 sessions, dry")
    }

    @Test func aSessionFarBelowTheCarsBestSaysSoRatherThanAShare() throws {
        // Under 1/2.5 of the car's best: a range no single car spans.
        let low = Self.entry("low", grip: 0.45)
        let entries = [low, Self.entry("b", grip: 1.2), Self.entry("c", grip: 1.25)]
        let limit = try #require(CarGrip.limit(for: low, among: entries))
        #expect(
            low.gripFarBelow(limit)
                == "This session reached 0.45 G at most, far below the 1.25 G the car's other sessions show: "
                + "too far apart to say how much of the grip it used.")
        let near = Self.entry("near", grip: 1.0)
        let nearLimit = try #require(CarGrip.limit(for: near, among: entries + [near]))
        #expect(near.gripFarBelow(nearLimit) == nil)
        #expect(low.gripFarBelow(limit, factor: 3) == nil, "the factor is a parameter")
    }

    @Test func theDriversAdjustmentDoesNotMakeASessionFarBelow() throws {
        let today = Self.entry("a", grip: 1.0)
        let limit = try #require(CarGrip.limit(for: today, among: [today], adjustment: 2))
        #expect(today.gripFarBelow(limit) == nil)
    }

    @Test func trendsLeaveOutASessionFarBelowTheCarsBest() throws {
        let trace = GripTrendsTests.trace(braking: 0.5, cornering: 0.5, coast: 0)
        var low = GripTrendsTests.entry("low", day: 2, trace: trace)
        low.grip?.envelope = GripEnvelope(circle: 0.35)
        let entries = [
            low, GripTrendsTests.entry("b", day: 3, trace: trace), GripTrendsTests.entry("c", day: 4, trace: trace),
        ]
        let points = GripTrends.points(for: entries, circuitKey: LogbookFilter.circuitKey(of: low), car: "Miata")
        #expect(points.map(\.entryID) == [entries[1].id, entries[2].id])
    }

    /// A gentle or short session well under the car's best — about 60% of it — is not far below:
    /// its low share is the true answer, so it gets one and stays in Trends.
    @Test func aSlowSessionStillGetsItsShare() throws {
        let trace = GripTrendsTests.trace(braking: 0.5, cornering: 0.5, coast: 0)
        var slow = GripTrendsTests.entry("slow", day: 2, trace: trace)
        slow.grip?.envelope = GripEnvelope(circle: 0.6)
        let entries = [
            slow, GripTrendsTests.entry("b", day: 3, trace: trace), GripTrendsTests.entry("c", day: 4, trace: trace),
        ]
        let limit = try #require(CarGrip.limit(for: slow, among: entries))
        #expect(abs(limit.best.peak - 1) < 1e-9)
        #expect(slow.gripFarBelow(limit) == nil)
        let use = try #require(slow.gripUse(against: limit))
        #expect(use.meanUsed < 0.8, "a low share, given")
        let points = GripTrends.points(for: entries, circuitKey: LogbookFilter.circuitKey(of: slow), car: "Miata")
        #expect(points.map(\.entryID) == entries.map(\.id))
    }

    @Test func aSessionReadBeforeIsReadAgain() throws {
        var entry = Self.entry("a", grip: 1.0)
        entry.gripMeasurement = 3
        #expect(entry.needsGripReading && entry.needsReadingAgain && entry.currentGrip == nil)
        entry.gripMeasurement = LogbookEntry.gripMeasurement
        #expect(!entry.needsGripReading)
    }
}
