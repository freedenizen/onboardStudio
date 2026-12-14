import Foundation
import Testing

@testable import TelemetryKit

/// #828: what learns a grip envelope from a session — the Logbook's limit for the car, the Analysis
/// window, the Grip Used attribute — reads each lap's G as Coaching does since #818, from the GPS
/// when what was recorded does not follow the car.
@Suite("Grip learned from checked G (#828)")
struct GripLearningTests {
    typealias Mapping = CoachingGapAndGTests.Mapping
    static let session = CoachingGapAndGTests.session
    static let same: Mapping = { long, lat, _ in (longitudinal: long, lateral: lat) }
    /// A logger that follows ISO 8855: a left turn positive.
    static let leftPositive: Mapping = { long, lat, _ in (longitudinal: long, lateral: -lat) }

    static func mapped(_ map: @escaping Mapping) throws -> TelemetrySession {
        try CoachingGapAndGTests.mapped(map)
    }

    /// `wrong` on the laps numbered `numbers`, `right` on the rest.
    static func onLaps(_ numbers: Set<Int>, _ wrong: @escaping Mapping, else right: @escaping Mapping) -> Mapping {
        let windows = session.laps.filter { numbers.contains($0.number) }.map { ($0.start, $0.end ?? $0.start) }
        return { long, lat, time in
            windows.contains { time >= $0.0 && time <= $0.1 } ? wrong(long, lat, time) : right(long, lat, time)
        }
    }

    static func envelope(_ session: TelemetrySession) throws -> GripEnvelope {
        try #require(GripEnvelope.measure(session))
    }

    static func close(_ one: GripEnvelope, _ other: GripEnvelope, within tolerance: Double = 1e-6) -> Bool {
        zip(one.reach, other.reach).allSatisfy { abs($0 - $1) <= tolerance }
    }

    /// What a build before #828 learned: every lap's recorded G as it is.
    /// `nil` when the recorded G showed no braking or no cornering, as swapped axes can.
    static func uncheckedEnvelope(_ session: TelemetrySession) -> GripEnvelope? {
        var old = session
        old.legacyMappedGUnchecked = true
        return GripEnvelope.measure(old)
    }

    // MARK: - The envelope a session shows

    @Test(arguments: ["swapped", "longitudinal reversed", "unrelated"])
    func gThatDoesNotFollowTheCarTeachesWhatTheGPSDoes(_ name: String) throws {
        let map =
            switch name {
            case "swapped": CoachingGapAndGTests.swapped
            case "longitudinal reversed": CoachingGapAndGTests.longitudinalReversed
            default: CoachingGapAndGTests.unrelated
            }
        let session = try Self.mapped(map)
        let learned = try Self.envelope(session)
        #expect(learned == (try Self.envelope(Self.session)), "\(name): as a session that records no G")
        #expect(learned != Self.uncheckedEnvelope(session), "\(name): not as recorded")
    }

    @Test func gThatFollowsTheCarIsReadAsRecorded() throws {
        for map in [Self.same, Self.leftPositive] {
            let session = try Self.mapped(map)
            #expect(try Self.envelope(session) == Self.uncheckedEnvelope(session))
        }
    }

    /// The logger's own G wrong on one lap and right on the others: the lap that is wrong comes
    /// from the GPS, the others as recorded.
    @Test func eachLapIsCheckedOnItsOwn() throws {
        let partly = try Self.mapped(Self.onLaps([1], CoachingGapAndGTests.swapped, else: Self.same))
        let right = try Self.mapped(Self.same)
        #expect(Self.close(try Self.envelope(partly), try Self.envelope(right)))
        let unchecked = try #require(Self.uncheckedEnvelope(partly))
        #expect(!Self.close(unchecked, try Self.envelope(right), within: 0.01))
    }

    /// A lap read from the GPS counts a turn the way the session's other laps do, so a left-positive
    /// logger's envelope is not mirrored lap against lap.
    @Test func aLapReadFromTheGPSTurnsTheWayTheSessionDoes() throws {
        let partly = try Self.mapped(
            Self.onLaps([1], CoachingGapAndGTests.longitudinalReversed, else: Self.leftPositive))
        let leftPositive = try Self.mapped(Self.leftPositive)
        #expect(Self.close(try Self.envelope(partly), try Self.envelope(leftPositive)))
    }

    @Test func aProjectSavedBeforeLearnsFromTheGAsRecorded() throws {
        var session = try Self.mapped(CoachingGapAndGTests.longitudinalReversed)
        session.legacyMappedGUnchecked = true
        let points = session.laps.filter(\.isComplete).compactMap { LapProfile(lap: $0, in: session) }
            .flatMap(CoachingAnalysis.points(of:))
        let learned = try Self.envelope(session)
        #expect(learned == GripEnvelope.measure(points, minimumPerSector: GripEnvelope.Options().minimumPerSector))
        #expect(learned != (try Self.envelope(Self.session)))
        #expect(learned.braking < learned.accelerating, "braking read as accelerating, as it was recorded")
    }

    @Test func theThresholdsAreTheOptions() throws {
        let session = try Self.mapped(CoachingGapAndGTests.swapped)
        var lenient = GChannelCheck.Options()
        lenient.minimumLongitudinalCorrelation = -1
        lenient.minimumLateralCorrelation = 0
        #expect(GripEnvelope.measure(session, gChannels: lenient) == Self.uncheckedEnvelope(session))
        #expect(GripEnvelope.measure(session) != Self.uncheckedEnvelope(session))
    }

    // MARK: - The Grip Used attribute

    static func gripUsed(_ session: TelemetrySession, checked: Bool = true) throws -> Channel {
        try #require(GripEnvelope.gripUsedChannel(of: session, gChannels: checked ? .init() : nil))
    }

    /// Every value within `tolerance`, but at the moment one lap ends and the next begins, which
    /// either lap's reading may give.
    static func close(_ one: Channel, _ other: Channel, within tolerance: Double = 1e-6) -> Bool {
        let seams = Set(session.laps.map(\.start))
        return one.times == other.times
            && one.values.indices.allSatisfy { index in
                seams.contains(one.times[index]) || abs(one.values[index] - other.values[index]) <= tolerance
            }
    }

    @Test func gripUsedReadsTheLapThatIsWrongFromTheGPS() throws {
        let partly = try Self.mapped(Self.onLaps([2], CoachingGapAndGTests.swapped, else: Self.same))
        let right = try Self.gripUsed(try Self.mapped(Self.same))
        #expect(Self.close(try Self.gripUsed(partly), right))
        #expect(!Self.close(try Self.gripUsed(partly, checked: false), right, within: 1), "as recorded, it differs")
    }

    @Test func gripUsedOfGThatFollowsTheCarIsUnchanged() throws {
        let session = try Self.mapped(Self.leftPositive)
        #expect(try Self.gripUsed(session) == (try Self.gripUsed(session, checked: false)))
    }
}
