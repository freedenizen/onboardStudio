import Foundation
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #890: a session whose GPS gave too few positions a second to read grip from feeds neither the
/// car's grip nor the Trends chart, and its Grip row says why there is no figure.
@Suite("Grip from a session with too few positions (#890)")
struct CarGripPoorGPSTests {
    /// A car lapping a 100 m circle at 25 m/s for a minute, a position every `1 / rate` seconds.
    static func session(rate: Double) -> TelemetrySession {
        let times = Array(stride(from: 0.0, to: 60, by: 1 / rate))
        let latitudes = times.map { time -> Double? in 38 + 100 * sin(0.25 * time) / 110_540 }
        let longitudes = times.map { time -> Double? in
            -122 + 100 * (1 - cos(0.25 * time)) / (111_320 * cos(38 * Double.pi / 180))
        }
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                RawColumn(name: "lat", unit: .degrees, suggestedRole: .latitude, values: latitudes),
                RawColumn(name: "lon", unit: .degrees, suggestedRole: .longitude, values: longitudes),
            ])
        return SessionBuilder.build(table)
    }

    /// A session of the car whose grip was read, its positions judged from a drive at `rate`.
    static func entry(_ hash: String, day: Int, rate: Double, peak: Double = 1) throws -> LogbookEntry {
        var entry = GripTrendsTests.entry(
            hash, day: day, trace: GripTrendsTests.trace(braking: 0.9, cornering: 0.9, coast: 0))
        entry.grip?.envelope = GripEnvelope(circle: peak)
        entry.readGPS(of: session(rate: rate))
        return entry
    }

    @Test func twoPositionsASecondAreTooFewToReadGripFrom() throws {
        let entry = try Self.entry("coarse", day: 2, rate: 2)
        #expect(entry.gps?.rated(with: .init()).rating == .poor)
        let hertz = try #require(entry.gripTooFewPositions())
        #expect(abs(hertz - 2) < 0.1)
        #expect(entry.soundGrip() == nil && entry.currentGrip != nil, "kept, but not read against the car")
        #expect(
            entry.gripNotRead()
                == "No figure: only 2 positions a second, and grip is read from 5 or more. The corners, and often "
                + "the G, are worked out from those positions.")
    }

    @Test func aFairOrGoodRateIsReadAsBefore() throws {
        for rate in [7.0, 25] {
            let entry = try Self.entry("r\(rate)", day: 2, rate: rate)
            #expect(entry.gripTooFewPositions() == nil && entry.gripNotRead() == nil)
            #expect(entry.soundGrip() != nil)
        }
    }

    @Test func positionsNotJudgedYetLeaveTheGripAsItWas() {
        let entry = GripTrendsTests.entry(
            "old", day: 2, trace: GripTrendsTests.trace(braking: 1, cornering: 1, coast: 0))
        #expect(entry.gps == nil && entry.gripTooFewPositions() == nil && entry.soundGrip() != nil)
    }

    @Test func itDoesNotFeedTheCarsGrip() throws {
        let coarse = try Self.entry("coarse", day: 2, rate: 2, peak: 1.8)
        let entries = [
            coarse, try Self.entry("b", day: 3, rate: 25, peak: 1.0), try Self.entry("c", day: 4, rate: 25, peak: 1.05),
        ]
        let limit = try #require(CarGrip.limit(for: entries[1], among: entries))
        #expect(limit.sessions == 2)
        #expect(abs(limit.best.peak - 1.05) < 1e-9, "the coarse session's 1.8 G is not the car's")
        // Asked for its own limit, it is read against the others' without adding to it.
        let own = try #require(CarGrip.limit(for: coarse, among: entries))
        #expect(own.sessions == 2 && abs(own.best.peak - 1.05) < 1e-9)
        #expect(CarGrip.limit(for: coarse, among: [coarse]) == nil)
    }

    @Test func itIsLeftOutOfTheTrendsChart() throws {
        let entries = [
            try Self.entry("coarse", day: 2, rate: 2, peak: 1.8), try Self.entry("b", day: 3, rate: 25),
            try Self.entry("c", day: 4, rate: 25),
        ]
        let points = GripTrends.points(for: entries, circuitKey: LogbookFilter.circuitKey(of: entries[0]), car: "Miata")
        #expect(points.map(\.entryID) == [entries[1].id, entries[2].id])
    }

    /// The thresholds are the driver's (Settings ▸ GPS Quality): poor only below 1 a second, the
    /// same session's grip counts.
    @Test func theDriversThresholdsDecide() throws {
        var lenient = GPSQuality.Options()
        lenient.poorRateHertz = 1
        let coarse = try Self.entry("coarse", day: 2, rate: 2, peak: 1.2)
        #expect(coarse.gripTooFewPositions(lenient) == nil && coarse.gripNotRead(lenient) == nil)
        let entries = [coarse, try Self.entry("b", day: 3, rate: 25, peak: 1.15)]
        let limit = try #require(CarGrip.limit(for: entries[1], among: entries, gps: lenient))
        #expect(limit.sessions == 2 && abs(limit.best.peak - 1.2) < 1e-9)
        let points = GripTrends.points(
            for: entries, circuitKey: LogbookFilter.circuitKey(of: coarse), car: "Miata", gps: lenient)
        #expect(points.count == 2)
    }
}
