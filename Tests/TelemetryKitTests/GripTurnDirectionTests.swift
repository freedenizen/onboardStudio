import Foundation
import Testing

@testable import TelemetryKit

/// #830: loggers disagree on which way lateral G counts — ISO 8855, which RaceChrono follows, makes a
/// left turn positive — so grip reads every lap with a turn right positive, as G from the GPS is:
/// the same driving learns the same envelope, a car's sessions from different loggers merge, and
/// Coaching sets a lap read from the GPS against the limit the right way round.
///
/// The fixture's stadium turns right only, so its envelope's left and right differ and a mirror
/// shows.
@Suite("Grip reads left and right the same way for every logger (#830)")
struct GripTurnDirectionTests {
    typealias Mapping = CoachingGapAndGTests.Mapping
    static let gps = GripLearningTests.session
    static let rightPositive = GripLearningTests.same
    static let leftPositive = GripLearningTests.leftPositive

    /// The same driving three ways: lateral G right positive, left positive, and none recorded.
    static func sessions(_ map: (@escaping Mapping) -> Mapping = { $0 }) throws -> [(
        name: String, session: TelemetrySession
    )] {
        [
            ("right positive", try GripLearningTests.mapped(map(rightPositive))),
            ("left positive", try GripLearningTests.mapped(map(leftPositive))),
            ("read from the GPS", gps),
        ]
    }

    static func close(_ one: GripEnvelope, _ other: GripEnvelope, _ tolerance: Double) -> Bool {
        GripLearningTests.close(one, other, within: tolerance)
    }

    @Test func theFixtureCornersHarderOneWay() throws {
        let envelope = try GripLearningTests.envelope(Self.gps)
        #expect(envelope.reach[4] > envelope.reach[12] + 0.1, "right-hand bends only: a mirror would show")
    }

    // MARK: - What a session learns

    @Test func theSameDrivingLearnsTheSameShapeWhicheverWayItsLoggerCounts() throws {
        let expected = try GripLearningTests.envelope(Self.gps)
        for (name, session) in try Self.sessions() {
            #expect(Self.close(try GripLearningTests.envelope(session), expected, 1e-6), "\(name)")
        }
    }

    /// A lap read from the GPS among laps that count a left turn positive: the whole session right
    /// positive, as before #830 the whole session was left positive.
    @Test func aLapReadFromTheGPSAmongLeftPositiveLapsLearnsTheSameShape() throws {
        let partly = try GripLearningTests.mapped(
            GripLearningTests.onLaps([1], CoachingGapAndGTests.longitudinalReversed, else: Self.leftPositive))
        #expect(Self.close(try GripLearningTests.envelope(partly), try GripLearningTests.envelope(Self.gps), 1e-6))
    }

    @Test func eachLapSaysWhichWayItCounts() throws {
        for (name, session) in try Self.sessions() {
            let laps = session.laps.filter(\.isComplete).compactMap { LapProfile(lap: $0, in: session) }
            let expected: LateralGConvention = name == "left positive" ? .leftPositive : .rightPositive
            #expect(laps.allSatisfy { $0.lateralGConvention() == expected }, "\(name)")
            #expect(GripEnvelope.lateralGConvention(in: session) == (name == "read from the GPS" ? nil : expected))
        }
    }

    /// Lateral G that follows the path neither way says nothing; a session whose laps all say
    /// nothing is left as it is.
    @Test func aSessionThatCannotSayIsLeftAsItIs() throws {
        var session = try GripLearningTests.mapped(CoachingGapAndGTests.unrelated)
        #expect(GripEnvelope.lateralGConvention(in: session) == nil)
        session.legacyMappedGUnchecked = true
        let points = session.laps.filter(\.isComplete).compactMap { LapProfile(lap: $0, in: session) }
            .flatMap(CoachingAnalysis.points(of:))
        let perSector = GripEnvelope.Options().minimumPerSector
        let asRecorded = GripEnvelope.measure(points, minimumPerSector: perSector)
        #expect(GripEnvelope.measure(session) == asRecorded, "as recorded")
    }

    @Test func theLateralThresholdIsTheOption() throws {
        let session = try GripLearningTests.mapped(Self.leftPositive)
        var strict = GChannelCheck.Options()
        strict.minimumLateralCorrelation = 1.01
        #expect(GripEnvelope.lateralGConvention(in: session, options: strict) == nil)
        #expect(GripEnvelope.lateralGConvention(in: session) == .leftPositive)
    }

    @Test func aMirroredEnvelopeSwapsLeftAndRight() throws {
        let envelope = try GripLearningTests.envelope(Self.gps)
        let mirrored = envelope.mirrored
        #expect(mirrored.reach[4] == envelope.reach[12] && mirrored.reach[12] == envelope.reach[4])
        #expect(mirrored.braking == envelope.braking && mirrored.accelerating == envelope.accelerating)
        #expect(mirrored.mirrored == envelope && envelope.drawn(.leftPositive) == mirrored)
        #expect(envelope.drawn(.rightPositive) == envelope)
        #expect(
            abs(mirrored.used(lateral: -0.3, longitudinal: -0.2) - envelope.used(lateral: 0.3, longitudinal: -0.2))
                < 1e-12)
    }

    // MARK: - A car's sessions together

    /// `CarGrip.limit` reads a car's sessions through `GripEnvelope.range`: one left-positive session
    /// and one read from the GPS no longer credit the car with its better side both ways.
    @Test func aCarWithOneOfEachKeepsLeftAndRightApart() throws {
        let left = try GripLearningTests.envelope(try GripLearningTests.mapped(Self.leftPositive))
        let gps = try GripLearningTests.envelope(Self.gps)
        let range = try #require(GripEnvelope.range(of: [left, gps]))
        #expect(Self.close(range.best, gps, 1e-6) && Self.close(range.typical, gps, 1e-6))
        #expect(range.best.reach[12] < range.best.reach[4] - 0.1)
    }

    // MARK: - Coaching

    /// A corner's grip use on lap 2, against the car's limit, for the same driving whichever way the
    /// logger counts; `readFromGPS` reverses lap 2's recorded longitudinal G, so Coaching reads it
    /// (and the reference) from the GPS.
    @Test(arguments: [false, true])
    func coachingReadsTheLapAgainstTheLimitTheRightWayRound(readFromGPS: Bool) throws {
        var options = CoachingOptions()
        options.gripEnvelope = try GripLearningTests.envelope(Self.gps)
        let wrongOnLap2: (@escaping Mapping) -> Mapping = { base in
            readFromGPS ? GripLearningTests.onLaps([2], CoachingGapAndGTests.longitudinalReversed, else: base) : base
        }
        let readings = try Self.sessions(wrongOnLap2).map { name, session in
            let analysis = try CoachingGapAndGTests.analyse(session, options: options)
            if name != "read from the GPS" { #expect(CoachingGapAndGTests.warnsOfG(analysis) == readFromGPS) }
            return (name, analysis.corners.map { ($0.lapGrip, $0.referenceGrip) })
        }
        let expected = try #require(readings.last?.1)
        #expect(!expected.isEmpty && expected.allSatisfy { $0.0 != nil && $0.1 != nil })
        for (name, corners) in readings {
            for (corner, want) in zip(corners, expected) {
                #expect(abs((corner.0?.meanUsed ?? 9) - (want.0?.meanUsed ?? 0)) < 1e-6, "\(name)")
                #expect(abs((corner.0?.peakUsed ?? 9) - (want.0?.peakUsed ?? 0)) < 1e-6, "\(name)")
                #expect(abs((corner.1?.meanUsed ?? 9) - (want.1?.meanUsed ?? 0)) < 1e-6, "\(name)")
            }
            #expect(corners.allSatisfy { ($0.0?.peakUsed ?? 9) < 2 }, "\(name): no corner reads twice the grip")
        }
    }

    // MARK: - The Grip Used attribute

    /// Grip Used is a share of the session's own envelope, so it is read in the session's own way
    /// round and comes to the same whichever way that is: a video saved before renders as it did.
    @Test func gripUsedIsTheSameWhicheverWayTheLoggerCounts() throws {
        let wrongOnLap2: (@escaping Mapping) -> Mapping = { base in
            GripLearningTests.onLaps([2], CoachingGapAndGTests.swapped, else: base)
        }
        let sessions = try Self.sessions(wrongOnLap2).prefix(2)
        let right = try GripLearningTests.gripUsed(sessions[0].session)
        let left = try GripLearningTests.gripUsed(sessions[1].session)
        #expect(GripLearningTests.close(left, right, within: 1e-6))
        let leftAll = try GripLearningTests.gripUsed(try GripLearningTests.mapped(Self.leftPositive))
        #expect(GripLearningTests.close(left, leftAll), "the lap from the GPS turns the way the session does")
    }
}

/// #830 in a video: a Corner Callout draws Coaching's grip notes, read in a render without a car's
/// limit, against the envelope the two laps reach. A lap set there against one of another session
/// whose logger counts a turn the other way was read mirrored; a project saved before keeps that
/// reading, and only that one.
@Suite("Coaching's grip across loggers in a project saved before (#830)")
struct GripTurnsPinTests {
    /// Each corner's (lap mean, lap peak, reference mean) for lap 2 of `lap`'s session against lap 1
    /// of `reference`'s, with no car limit, as a render reads it.
    static func readings(lap: TelemetrySession, reference: TelemetrySession) throws -> [[Double]] {
        let lapProfile = try CoachingGapAndGTests.profile(2, in: lap)
        let referenceProfile = try CoachingGapAndGTests.profile(1, in: reference)
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: lapProfile, in: lap, reference: referenceProfile, referencePhrase: "the other day",
                sameSession: false))
        return analysis.corners.map { corner in
            [corner.lapGrip?.meanUsed ?? -1, corner.lapGrip?.peakUsed ?? -1, corner.referenceGrip?.meanUsed ?? -1]
        }
    }

    static func close(_ one: [[Double]], _ other: [[Double]], within tolerance: Double) -> Bool {
        one.count == other.count
            && zip(one, other).allSatisfy { zip($0, $1).allSatisfy { abs($0 - $1) <= tolerance } }
    }

    @Test func aLapAgainstAnotherLoggersLapReadsAsTheSameDriving() throws {
        let right = try GripLearningTests.mapped(GripLearningTests.same)
        let left = try GripLearningTests.mapped(GripLearningTests.leftPositive)
        let expected = try Self.readings(lap: right, reference: right)
        #expect(!expected.isEmpty && expected.allSatisfy { !$0.contains(-1) })
        #expect(Self.close(try Self.readings(lap: left, reference: right), expected, within: 1e-6))
        #expect(Self.close(try Self.readings(lap: right, reference: left), expected, within: 1e-6))
        #expect(Self.close(try Self.readings(lap: left, reference: GripLearningTests.session), expected, within: 1e-6))
    }

    /// The pin keeps only what a render draws, which has no car's limit: the Coaching window of a
    /// project saved before, read against the limit the Logbook learns right positive, reads a
    /// left-positive logger's laps the right way round, as and with laps read from the GPS.
    @Test(arguments: [false, true])
    func aProjectSavedBeforeIsReadAgainstTheCarsLimitTheRightWayRound(readFromGPS: Bool) throws {
        var options = CoachingOptions()
        options.gripEnvelope = try GripLearningTests.envelope(GripLearningTests.session)
        let map: (@escaping CoachingGapAndGTests.Mapping) -> CoachingGapAndGTests.Mapping = { base in
            readFromGPS ? GripLearningTests.onLaps([2], CoachingGapAndGTests.longitudinalReversed, else: base) : base
        }
        var left = try GripLearningTests.mapped(map(GripLearningTests.leftPositive))
        left.legacyGripTurnsAsRecorded = true
        let right = try GripLearningTests.mapped(map(GripLearningTests.same))
        func use(_ session: TelemetrySession) throws -> [[Double]] {
            try CoachingGapAndGTests.analyse(session, options: options).corners.map { corner in
                [corner.lapGrip?.meanUsed ?? -1, corner.lapGrip?.peakUsed ?? -1, corner.referenceGrip?.meanUsed ?? -1]
            }
        }
        let expected = try use(right)
        #expect(!expected.isEmpty && expected.allSatisfy { !$0.contains(-1) })
        #expect(Self.close(try use(left), expected, within: 1e-6))
    }

    /// Under the pin, each lap's lateral G as recorded: the numbers a build before #830 gave,
    /// measured on the synthetic fixture at #829.
    @Test func aProjectSavedBeforeReadsEachLapAsRecorded() throws {
        let right = try GripLearningTests.mapped(GripLearningTests.same)
        var left = try GripLearningTests.mapped(GripLearningTests.leftPositive)
        left.legacyGripTurnsAsRecorded = true
        let old = try Self.readings(lap: left, reference: right)
        #expect(Self.close(old, [[0.788, 1.457, 0.806], [0.787, 1.451, 0.807]], within: 0.001))
        #expect(!Self.close(old, try Self.readings(lap: right, reference: right), within: 0.1))
        // Within one session it was never mirrored, so the pin changes nothing there.
        #expect(
            Self.close(
                try Self.readings(lap: left, reference: left), try Self.readings(lap: right, reference: right),
                within: 1e-6))
    }
}
