import Foundation
import Testing

@testable import TelemetryKit

/// #818: the gap in Coaching's opening line is the difference of the two lap times printed beside
/// it, and G mapped to channels that do not follow the car is read from the GPS instead.
@Suite("Coaching gap and mapped G (#818)")
struct CoachingGapAndGTests {
    static let session = CoachingFixture.session(drivings: [.init(), CoachingFixture.slow, .init()], pedals: true)

    static func profile(_ number: Int, in session: TelemetrySession) throws -> LapProfile {
        let lap = try #require(session.laps.first { $0.number == number })
        return try #require(LapProfile(lap: lap, in: session))
    }

    // MARK: - The gap

    /// The two times and the gap a headline prints, as numbers.
    struct Printed {
        let lap: Double
        let reference: Double
        let gap: Double
    }

    static func printed(_ headline: String) throws -> Printed {
        let times = headline.matches(of: /\d+:\d{2}\.\d{2}/).compactMap { TimeParsing.seconds(from: String($0.output)) }
        let gap = try #require(headline.firstMatch(of: /: (\d+\.\d{2}) s (behind|ahead)/))
        let seconds = try #require(Double(gap.output.1))
        try #require(times.count == 2, "\(headline)")
        return Printed(lap: times[0], reference: times[1], gap: gap.output.2 == "behind" ? seconds : -seconds)
    }

    /// Lap 2 run on past its line, so it is longer than lap 1 by a few dozen metres.
    static func longerLap(in session: TelemetrySession) throws -> LapProfile {
        let lap = try #require(session.laps.first { $0.number == 2 })
        let end = try #require(lap.end)
        return try #require(
            LapProfile(window: .init(start: lap.start, end: end + 1.5), in: session, label: "Lap 2", lapNumber: 2))
    }

    @Test(arguments: [true, false])
    func theGapIsTheDifferenceOfTheTwoTimesPrinted(sameSession: Bool) throws {
        let session = Self.session
        let lap = try Self.longerLap(in: session)
        let reference = try Self.profile(1, in: session)
        #expect(lap.lengthMeters > reference.lengthMeters + 20)
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: lap, in: session, reference: reference, referencePhrase: "lap 1", sameSession: sameSession))
        #expect(analysis.delta.alignment == (sameSession ? .distance : .byPosition))
        // The trace ends where the reference lap ends, with the lap's last metres still to go.
        #expect(abs(analysis.delta.total - analysis.totalLoss) > 0.5)
        let shown = try Self.printed(analysis.headline(lapNumber: 2, units: .metric))
        #expect(abs(shown.gap - (shown.lap - shown.reference)) < 0.001, "\(shown)")
        #expect(abs(analysis.totalLoss - shown.gap) < 0.001)
        #expect(CoachingReport(analysis).totalLoss == analysis.totalLoss)
    }

    @Test func aLapAheadReadsAhead() throws {
        let session = Self.session
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: try Self.profile(1, in: session), in: session, reference: try Self.profile(2, in: session),
                referencePhrase: "lap 2", sameSession: true))
        let shown = try Self.printed(analysis.headline(lapNumber: 1, units: .metric))
        #expect(shown.gap < 0)
        #expect(abs(shown.gap - (shown.lap - shown.reference)) < 0.001)
    }

    @Test func eachTimeCountsAsItIsPrinted() {
        // 0:44.104 and 0:44.096 both print 0:44.10: no gap on screen, none in words.
        #expect(CoachingAnalysis.lapTimeDifference(44.104, 44.096) == 0)
        #expect(CoachingAnalysis.lapTimeDifference(61.236, 59.994) == 1.25)
    }

    @Test func aProjectSavedBeforeKeepsTheGapAtTheReferencesEnd() throws {
        var session = Self.session
        session.legacyGapAtReferenceEnd = true
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: try Self.longerLap(in: session), in: session, reference: try Self.profile(1, in: session),
                referencePhrase: "lap 1", sameSession: true))
        #expect(analysis.totalLoss == analysis.delta.total)
    }

    // MARK: - Mapped G

    /// What the two G channels hold at a grid point.
    typealias Held = (longitudinal: Double, lateral: Double)
    /// Turns a grid point's GPS G (longitudinal, lateral) and its time into what the channels hold.
    typealias Mapping = @Sendable (_ longitudinal: Double, _ lateral: Double, _ time: Double) -> Held

    /// `session` with Lateral G and Longitudinal G recorded as `map` says.

    static func mapped(_ map: Mapping, in session: TelemetrySession = session) throws -> TelemetrySession {
        var times: [Double] = []
        var longitudinal: [Double] = []
        var lateral: [Double] = []
        for lap in session.laps where lap.isComplete {
            let profile = try #require(LapProfile(lap: lap, in: session))
            let gpsLongitudinal = try #require(profile.channels[.longitudinalG])
            let gpsLateral = try #require(profile.channels[.lateralG])
            for index in profile.times.indices where profile.times[index] > (times.last ?? -.infinity) {
                let value = map(gpsLongitudinal[index], gpsLateral[index], profile.times[index])
                times.append(profile.times[index])
                longitudinal.append(value.longitudinal)
                lateral.append(value.lateral)
            }
        }
        var mapped = session
        mapped.add(Channel(role: .longitudinalG, name: "accel x", unit: .gForce, times: times, values: longitudinal))
        mapped.add(Channel(role: .lateralG, name: "accel y", unit: .gForce, times: times, values: lateral))
        return mapped
    }

    static func analyse(_ session: TelemetrySession, options: CoachingOptions = CoachingOptions()) throws
        -> CoachingAnalysis
    {
        try #require(
            CoachingAnalysis.analyse(lap: session.laps[1], reference: .sessionBest, in: session, options: options))
    }

    /// Whether the analysis warns that its G did not follow the car, either way.
    static func warnsOfG(_ analysis: CoachingAnalysis) -> Bool {
        analysis.warnings.contains { warning in
            if case .gChannelsDoNotFollowCar = warning { true } else { false }
        }
    }

    static let swapped: Mapping = { long, lat, _ in (longitudinal: lat, lateral: long) }
    static let longitudinalReversed: Mapping = { long, lat, _ in (longitudinal: -long, lateral: lat) }
    /// Another quantity altogether: something that swings at its own pace, whatever the car does.
    static let unrelated: Mapping = { _, _, time in
        (longitudinal: 0.4 * sin(time * 2.7), lateral: 0.6 * cos(time * 1.9))
    }

    @Test func gThatFollowsTheCarAgreesAndIsRead() throws {
        let session = try Self.mapped { long, lat, _ in (long, lat) }
        let profile = try Self.profile(2, in: session)
        let check = try #require(GChannelCheck(profile))
        #expect(check.followsCar)
        #expect(try #require(check.longitudinal) > 0.9 && abs(try #require(check.lateral)) > 0.9)
        let analysis = try Self.analyse(session)
        #expect(!analysis.gFromGPS && !Self.warnsOfG(analysis))
        #expect(analysis.lap.source(of: .longitudinalG) == .recorded)
        #expect(analysis.reference.source(of: .lateralG) == .recorded)
    }

    /// RaceChrono follows ISO 8855, where a left turn is positive: a logger's convention, not a
    /// wrong channel (`TurnDirection`).
    @Test func lateralGPositiveForALeftTurnStillAgrees() throws {
        let session = try Self.mapped { long, lat, _ in (long, -lat) }
        let check = try #require(GChannelCheck(try Self.profile(2, in: session)))
        #expect(check.followsCar && (check.lateral ?? 0) < -0.9)
        #expect(!Self.warnsOfG(try Self.analyse(session)))
    }

    @Test func noRecordedGIsNoCheckAndNoWarning() throws {
        #expect(GChannelCheck(try Self.profile(2, in: Self.session)) == nil)
        let analysis = try Self.analyse(Self.session)
        #expect(!analysis.gFromGPS && !Self.warnsOfG(analysis))
    }

    @Test(arguments: ["swapped", "longitudinal reversed", "unrelated"])
    func gThatDoesNotFollowTheCarIsReadFromTheGPS(_ name: String) throws {
        let map =
            switch name {
            case "swapped": Self.swapped
            case "longitudinal reversed": Self.longitudinalReversed
            default: Self.unrelated
            }
        let session = try Self.mapped(map)
        let check = try #require(GChannelCheck(try Self.profile(2, in: session)))
        #expect(!check.followsCar, "\(name): \(check)")

        let analysis = try Self.analyse(session)
        let plain = try Self.analyse(Self.session)
        #expect(analysis.gFromGPS)
        #expect(analysis.warnings.filter { $0 == .gChannelsDoNotFollowCar(mappedByUser: false) }.count == 1)
        #expect(analysis.lap.source(of: .longitudinalG) == .speedTrace)
        #expect(analysis.reference.source(of: .lateralG) == .position)
        // Read just as a session that records no G is: grip, peak braking, every note.
        #expect(analysis.corners.contains { $0.lapGrip != nil })
        #expect(analysis.corners.map(\.lapGrip) == plain.corners.map(\.lapGrip))
        #expect(analysis.corners.map(\.referenceGrip) == plain.corners.map(\.referenceGrip))
        #expect(analysis.corners.map(\.lap.peakBrakingG) == plain.corners.map(\.lap.peakBrakingG))
        #expect(analysis.opportunities.map(\.note) == plain.opportunities.map(\.note))
    }

    /// Map Attributes can help only when the user sent a column to Lateral G or Longitudinal G; a
    /// logger's own channels can be off too, while it calibrates or after it is moved.
    @Test func theWarningSaysWhetherTheUserMappedTheG() throws {
        var session = try Self.mapped(Self.swapped)
        #expect(try Self.analyse(session).warnings.contains(.gChannelsDoNotFollowCar(mappedByUser: false)))
        session.mappedByUser = [.lateralG]
        #expect(try Self.analyse(session).warnings.contains(.gChannelsDoNotFollowCar(mappedByUser: true)))
        session.mappedByUser = [.speed]
        #expect(try Self.analyse(session).warnings.contains(.gChannelsDoNotFollowCar(mappedByUser: false)))
    }

    /// A lap whose own G is wrong reads its reference's from the GPS too, so one card never sets a
    /// wrong channel against a right one.
    @Test func bothLapsAreReadTheSameWay() throws {
        let session = try Self.mapped(Self.swapped)
        let reference = try Self.profile(1, in: Self.session)  // records no G
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: try Self.profile(2, in: session), in: session, reference: reference, referencePhrase: "lap 1",
                sameSession: true))
        #expect(analysis.gFromGPS)
        #expect(analysis.lap.source(of: .lateralG) == .position)
        #expect(analysis.reference.source(of: .lateralG) == .position)
    }

    @Test func theThresholdsAreTheOptions() throws {
        let right = try Self.profile(2, in: try Self.mapped { long, lat, _ in (long, lat) })
        let swapped = try Self.profile(2, in: try Self.mapped(Self.swapped))
        var strict = GChannelCheck.Options()
        strict.minimumLongitudinalCorrelation = 1.01
        #expect(GChannelCheck(right, options: strict)?.followsCar == false)
        strict = GChannelCheck.Options()
        strict.minimumLateralCorrelation = 1.01
        #expect(GChannelCheck(right, options: strict)?.followsCar == false)
        var lenient = GChannelCheck.Options()
        lenient.minimumLongitudinalCorrelation = -1
        lenient.minimumLateralCorrelation = 0
        #expect(GChannelCheck(swapped, options: lenient)?.followsCar == true)
        // Nothing moves enough to judge: nothing is held against the channels.
        var still = GChannelCheck.Options()
        still.minimumSpreadG = 10
        let unjudged = try #require(GChannelCheck(swapped, options: still))
        #expect(unjudged.followsCar && unjudged.longitudinal == nil && unjudged.lateral == nil)

        var options = CoachingOptions()
        options.gChannels = lenient
        let analysis = try Self.analyse(try Self.mapped(Self.swapped), options: options)
        #expect(!analysis.gFromGPS && analysis.lap.source(of: .lateralG) == .recorded)
    }

    @Test func aProjectSavedBeforeReadsItsMappedGUnchecked() throws {
        var session = try Self.mapped(Self.swapped)
        session.legacyMappedGUnchecked = true
        let analysis = try Self.analyse(session)
        #expect(!analysis.gFromGPS && !Self.warnsOfG(analysis))
        #expect(analysis.lap.source(of: .lateralG) == .recorded)
        #expect(analysis.reference.source(of: .longitudinalG) == .recorded)
    }
}
