import Foundation
import Importers
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #830 through the Logbook: one car's sessions from loggers that count a turn either way — and one
/// that records no G — keep the same grip, so the car's limit, the grip its best laps used and the
/// Analysis window's share of it do not mirror left and right.
@Suite("A car's grip from loggers that count turns either way (#830)")
struct CarGripTurnDirectionTests {
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/coaching-laps.csv")

    enum Logger: String, CaseIterable {
        case rightPositive = "right positive"
        case leftPositive = "left positive"
        case none = "no G recorded"
    }

    /// The fixture's driving with Lateral G and Longitudinal G recorded as `logger` would: the G the
    /// GPS says, lateral counted its way.
    static func session(_ logger: Logger) throws -> TelemetrySession {
        let session = try RaceRenderCSVImporter().importSession(at: fixture, options: SessionBuilder.Options())
        guard logger != .none else { return session }
        var times: [Double] = []
        var longitudinal: [Double] = []
        var lateral: [Double] = []
        for lap in session.laps where lap.isComplete {
            let profile = try #require(LapProfile(lap: lap, in: session))
            let long = try #require(profile.channels[.longitudinalG])
            let lat = try #require(profile.channels[.lateralG])
            for index in profile.times.indices where profile.times[index] > (times.last ?? -.infinity) {
                times.append(profile.times[index])
                longitudinal.append(long[index])
                lateral.append(logger == .leftPositive ? -lat[index] : lat[index])
            }
        }
        var recorded = session
        recorded.add(Channel(role: .longitudinalG, name: "accel x", unit: .gForce, times: times, values: longitudinal))
        recorded.add(Channel(role: .lateralG, name: "accel y", unit: .gForce, times: times, values: lateral))
        return recorded
    }

    static func entry(_ logger: Logger) throws -> LogbookEntry {
        var entry = GarageTests.entry(logger.rawValue, car: "Miata")
        let session = try session(logger)
        entry.grip = try #require(GripRecord(session: session))
        entry.gripMeasurement = LogbookEntry.gripMeasurement
        return entry
    }

    /// Recorded G is resampled onto the lap's grid where G from the GPS is not, so the two agree
    /// to within a few thousandths of a g; a mirror differs by more than a tenth of one here.
    static func close(_ one: GripEnvelope, _ other: GripEnvelope, within tolerance: Double = 0.01) -> Bool {
        zip(one.reach, other.reach).allSatisfy { abs($0 - $1) < tolerance }
    }

    @Test func everyLoggerKeepsTheSameGrip() throws {
        let expected = try #require(try Self.entry(.none).grip)
        #expect(expected.envelope.reach[4] > expected.envelope.reach[12] + 0.1, "the fixture turns right harder")
        let right = try #require(try Self.entry(.rightPositive).grip)
        let left = try #require(try Self.entry(.leftPositive).grip)
        #expect(Self.close(left.envelope, right.envelope, within: 1e-9) && left.bestLap == right.bestLap)
        for logger in Logger.allCases {
            let grip = try #require(try Self.entry(logger).grip)
            #expect(Self.close(grip.envelope, expected.envelope), "\(logger.rawValue)")
            let lateral = try #require(grip.bestLap?.lateral)
            let want = try #require(expected.bestLap?.lateral)
            #expect(
                zip(lateral, want).allSatisfy { abs($0 - $1) < 0.02 }, "\(logger.rawValue): best lap right positive")
        }
    }

    @Test func aCarWithSessionsFromBothKindsOfLoggerKeepsLeftAndRightApart() throws {
        let left = try Self.entry(.leftPositive)
        let none = try Self.entry(.none)
        let limit = try #require(CarGrip.limit(for: left, among: [left, none]))
        let own = try #require(none.grip?.envelope)
        #expect(Self.close(limit.best, own) && Self.close(limit.typical, own))
        let used = try #require(left.grip?.bestLap.flatMap { GripUse.measure($0, envelope: limit.limit) })
        let usedByNone = try #require(none.grip?.bestLap.flatMap { GripUse.measure($0, envelope: limit.limit) })
        #expect(abs(used.meanUsed - usedByNone.meanUsed) < 0.01)
    }

    /// An entry learned before #830 waits to be read again; until it is, the car's limit and its
    /// best lap's share leave it out rather than set a mirrored envelope beside the others.
    @Test func anEntryStillToBeReadAgainIsLeftOut() throws {
        var stale = try Self.entry(.leftPositive)
        let mirrored = try #require(stale.grip?.envelope.mirrored)
        stale.grip?.envelope = mirrored
        stale.gripMeasurement = 2
        let none = try Self.entry(.none)
        #expect(stale.needsGripReading && stale.currentGrip == nil && none.currentGrip == none.grip)
        let limit = try #require(CarGrip.limit(for: none, among: [stale, none]))
        #expect(limit.sessions == 1 && limit.best == none.grip?.envelope)
        #expect(stale.gripUse(against: limit) == nil && none.gripUse(against: limit) != nil)
        #expect(CarGrip.limit(for: stale, among: [stale]) == nil, "no limit until one is read")
    }

    /// The friction circle draws a lap's points as recorded, so a left-positive lap's are mirrored
    /// against the target, and read back the right way round.
    @Test func theAnalysisTargetReadsALeftPositiveLapTheRightWayRound() throws {
        let envelope = try #require(try Self.entry(.none).grip?.envelope)
        let target = GripTarget(envelope: envelope, source: .session)
        let points: [(lateral: Double, longitudinal: Double)] = [(0.3, -0.1), (0.25, 0.05)]
        let mirrored = points.map { (lateral: -$0.lateral, longitudinal: $0.longitudinal) }
        #expect(abs(target.mostUsed(mirrored, drawn: .leftPositive) - target.mostUsed(points)) < 1e-12)
        #expect(abs(target.mostUsed(mirrored) - target.mostUsed(points)) > 0.01, "read as recorded, it differs")

        let session = try Self.session(.leftPositive)
        let profiles = session.laps.filter(\.isComplete).prefix(2).compactMap { LapProfile(lap: $0, in: session) }
        let analysis = try #require(
            LapAnalysis(
                profiles: profiles.map { ("lap", $0) },
                lateralG: profiles.map { $0.lateralGConvention(in: session) }))
        let ways = analysis.traces.map(\.lateralG)
        #expect(ways == [.leftPositive, .leftPositive])
        #expect(LapAnalysis(profiles: profiles.map { ("lap", $0) })?.reference.lateralG == .rightPositive)
    }
}
