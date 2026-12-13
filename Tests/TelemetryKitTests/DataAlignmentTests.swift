import Foundation
import Testing

@testable import TelemetryKit

/// #562: a second logger lined up with the first by a channel both recorded.
@Suite("Lining up a second data file (#562)")
struct DataAlignmentTests {
    /// Revs that rise and fall as a lap's would, never repeating exactly.
    static func rpm(_ t: Double) -> Double {
        4_500 + 1_800 * sin(t / 3.1) + 900 * sin(t / 1.27 + 1) + 400 * sin(t / 0.53)
    }

    static func session(
        _ role: ChannelRole, unit: TelemetryUnit, from: Double, to: Double, step: Double, shift: Double = 0,
        scale: Double = 1, value: (Double) -> Double = rpm
    ) -> TelemetrySession {
        let times = Array(stride(from: from, to: to, by: step))
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                RawColumn(
                    name: role.identifier, unit: unit, suggestedRole: role,
                    values: times.map { value($0 + shift) * scale })
            ])
        return SessionBuilder.build(table)
    }

    @Test func anECULogIsLinedUpByItsRPM() throws {
        let gps = Self.session(.rpm, unit: .rpm, from: 0, to: 300, step: 0.1)
        // The ECU started 37.5 s into the GPS logger's session, on its own clock, at 20 Hz.
        let ecu = Self.session(.rpm, unit: .rpm, from: 0, to: 200, step: 0.05, shift: 37.5)
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(result.role == .rpm)
        #expect(abs(result.offset - 37.5) < 0.15)
        #expect(result.isConfident)
        // The whole of the ECU's 200 s lay over the GPS logger's: a long, clear match (#842).
        #expect(result.overlap > 190)
        #expect(result.hasEnoughOverlap)
        // It begins where its clock says, against the GPS logger's start.
        #expect(abs(result.begins - 37.5) < 0.15)
    }

    @Test func aLongerSecondFileFitsTheOtherWay() throws {
        let short = Self.session(.rpm, unit: .rpm, from: 0, to: 120, step: 0.1, shift: 60)
        let long = Self.session(.rpm, unit: .rpm, from: 0, to: 400, step: 0.1)
        let result = try #require(DataAlignment.align(long, to: short))
        // long's second 60 is short's second 0.
        #expect(abs(result.offset + 60) < 0.15)
    }

    @Test func speedInAnotherUnitStillLinesUp() throws {
        let speed: (Double) -> Double = { 30 + 12 * sin($0 / 4) + 5 * sin($0 / 1.3) }
        let gps = Self.session(.speed, unit: .metersPerSecond, from: 0, to: 240, step: 0.1, value: speed)
        let ecu = Self.session(
            .speed, unit: .kilometersPerHour, from: 0, to: 150, step: 0.1, shift: 20, scale: 3.6, value: speed)
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(abs(result.offset - 20) < 0.15)
    }

    @Test func nothingSharedOrFlatSaysNothing() {
        let rpm = Self.session(.rpm, unit: .rpm, from: 0, to: 100, step: 0.1)
        let throttle = Self.session(.throttle, unit: .percent, from: 0, to: 100, step: 0.1) { _ in 50 }
        #expect(DataAlignment.sharedRoles(rpm, throttle).isEmpty)
        #expect(DataAlignment.align(throttle, to: rpm) == nil)
        let flat = Self.session(.rpm, unit: .rpm, from: 0, to: 100, step: 0.1) { _ in 3_000 }
        #expect(DataAlignment.align(flat, to: rpm) == nil)
    }

    @Test func rpmComesFirstAmongWhatTheyShare() {
        let a = Self.session(.rpm, unit: .rpm, from: 0, to: 10, step: 0.1)
        #expect(DataAlignment.sharedRoles(a, a) == [.rpm])
    }

    // MARK: - Too little data, and channels that cannot place a file (#842)

    /// Two files of a couple of seconds whose revs rise and fall alike match at 1.00 — and the
    /// match means nothing, so it is not trusted and says why.
    @Test func aShortOverlapIsNotConfidentWhateverItsScore() throws {
        let a = Self.session(.rpm, unit: .rpm, from: 0, to: 2.5, step: 0.1)
        let b = Self.session(.rpm, unit: .rpm, from: 0, to: 2.5, step: 0.1, shift: 0.05)
        let result = try #require(DataAlignment.align(b, to: a))
        #expect(result.score > 0.95)
        #expect(result.overlap < 3)
        #expect(!result.hasEnoughOverlap)
        #expect(!result.isConfident)
        // Whatever the score: a perfect correlation over too little data is still not trusted.
        let perfect = DataAlignment.Result(
            offset: 0, role: .rpm, score: 1, prominence: 1, hasRival: true, overlap: 19.9,
            minimumOverlap: DataAlignment.defaultMinimumOverlap, begins: 0)
        #expect(!perfect.isConfident)
        // The minimum is a parameter: asked for less, the same short pair is held to less.
        let lenient = try #require(DataAlignment.align(b, to: a, minimumOverlap: 1))
        #expect(lenient.hasEnoughOverlap)
    }

    /// Without a rival placement, a moderate score has nothing to stand out from.
    @Test func aModerateScoreWithNoRivalIsNotConfident() {
        let lonely = DataAlignment.Result(
            offset: 0, role: .rpm, score: 0.6, prominence: 1, hasRival: false, overlap: 25,
            minimumOverlap: DataAlignment.defaultMinimumOverlap, begins: 0)
        #expect(!lonely.isConfident)
        let beaten = DataAlignment.Result(
            offset: 0, role: .rpm, score: 0.6, prominence: 0.4, hasRival: true, overlap: 25,
            minimumOverlap: DataAlignment.defaultMinimumOverlap, begins: 0)
        #expect(beaten.isConfident)
    }

    /// A single standing start of half a minute — away, up to speed, braking, stopped — still lines
    /// up: the minimum is short enough for a real short log.
    @Test func aStandingStartOfHalfAMinuteLinesUp() throws {
        let run: (Double) -> Double = { t in
            switch t {
            case ..<5: 0
            case ..<15: 4 * (t - 5) - 0.08 * (t - 5) * (t - 5)
            case ..<25: max(0, 32 - 3.2 * (t - 15))
            default: 0
            }
        }
        let gps = Self.session(.speed, unit: .metersPerSecond, from: 0, to: 32, step: 0.1, value: run)
        let ecu = Self.session(.speed, unit: .metersPerSecond, from: 0, to: 26, step: 0.05, shift: 3, value: run)
        #expect(DataAlignment.sharedRoles(gps, ecu) == [.speed])
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(abs(result.offset - 3) < 0.15)
        #expect(result.hasEnoughOverlap)
        #expect(result.isConfident)
    }

    /// A session of revs alongside channels a logger names itself: a counter, a clock, a fix type
    /// that steps between a few states, a satellite count that never moves, and an analog channel
    /// that does vary.
    static func loggerSession(revs: (Double) -> Double = rpm) -> TelemetrySession {
        let times = Array(stride(from: 0.0, to: 120, by: 0.1))
        func column(_ name: String, _ role: ChannelRole, _ value: (Double) -> Double) -> RawColumn {
            RawColumn(name: name, suggestedRole: role, values: times.map(value))
        }
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                RawColumn(name: "rpm", unit: .rpm, suggestedRole: .rpm, values: times.map(revs)),
                column("gear", .gear) { t in (1 + (t / 7).rounded(.down).truncatingRemainder(dividingBy: 4)) },
                column("fragment_id", .aux("fragment_id")) { t in (t / 10).rounded(.down) },
                column("elapsed_time", .aux("elapsed_time")) { t in 1_000 + t },
                column("fix_type", .aux("fix_type")) { t in t.truncatingRemainder(dividingBy: 20) < 15 ? 3 : 2 },
                column("satellites", .aux("satellites")) { _ in 13 },
                column("analog_2", .aux("analog_2")) { t in 600 + 200 * sin(t / 2.3) + 50 * sin(t / 0.7) },
            ])
        return SessionBuilder.build(table)
    }

    @Test func countersClocksFlatChannelsAndStatusesAreNotOffered() throws {
        let a = Self.loggerSession()
        let b = Self.loggerSession()
        let roles = DataAlignment.sharedRoles(a, b)
        #expect(roles == [.rpm, .gear, .aux("analog_2")])
        #expect(!DataAlignment.canPlace(try #require(a[.aux("fix_type")])))
        // A gear holds a few values too, but steps when the driver acts: a known role is spared the
        // status test, never the counter or flat ones.
        #expect(DataAlignment.canPlace(try #require(a[.gear])))
        // Asked to allow more states, a fix type that varies is offered after all.
        let lenient = DataAlignment.ChannelTest(maximumStatusValues: 1)
        #expect(DataAlignment.sharedRoles(a, b, test: lenient).contains(.aux("fix_type")))
    }

    /// Revs that only climb — two seconds of a pull — read alike wherever they are slid to.
    @Test func revsThatOnlyClimbAreNotOffered() {
        let climbing = Self.loggerSession { t in 3_000 + 40 * t }
        #expect(!DataAlignment.sharedRoles(climbing, Self.loggerSession()).contains(.rpm))
    }

    // MARK: - Long files that overlap only in part (#842)

    /// Revs that never repeat: twelve swings of unrelated periods, 0.7 s to 23 s, so no stretch of
    /// twenty seconds reads like another. (`rpm` repeats itself closely every 96 s.)
    static func drive(_ t: Double) -> Double {
        (1...12).reduce(4_500) { sum, k in
            let period = 0.5 * pow(1.37, Double(k))
            return sum + 2_400 / Double(k).squareRoot() * sin(t / period + 2.1 * Double(k * k))
        }
    }

    /// An ECU log switched on at ignition, 40 s before the GPS logger, sharing 110 s with it.
    @Test func anOtherFileThatStartsBeforeTheReferenceLinesUp() throws {
        let gps = Self.session(.rpm, unit: .rpm, from: 0, to: 200, step: 0.1, value: Self.drive)
        let ecu = Self.session(.rpm, unit: .rpm, from: 0, to: 150, step: 0.05, shift: -40, value: Self.drive)
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(abs(result.offset + 40) < 0.15)
        #expect(abs(result.begins + 40) < 0.15)
        #expect(abs(result.overlap - 110) < 1)
        #expect(result.isConfident)
    }

    /// An ECU log that runs on 70 s after the GPS logger stopped, sharing 80 s with it.
    @Test func anOtherFileThatRunsPastTheReferenceLinesUp() throws {
        let gps = Self.session(.rpm, unit: .rpm, from: 0, to: 200, step: 0.1, value: Self.drive)
        let ecu = Self.session(.rpm, unit: .rpm, from: 0, to: 150, step: 0.05, shift: 120, value: Self.drive)
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(abs(result.offset - 120) < 0.15)
        #expect(abs(result.begins - 120) < 0.15)
        #expect(abs(result.overlap - 80) < 1)
        #expect(result.isConfident)
    }

    /// Two long files that share only 15 s: the true placement is too short to trust, and no other
    /// placement is trusted in its place.
    @Test func longFilesThatShareLessThanTheMinimumAreNotConfident() throws {
        let gps = Self.session(.rpm, unit: .rpm, from: 0, to: 200, step: 0.1, value: Self.drive)
        let ecu = Self.session(.rpm, unit: .rpm, from: 0, to: 150, step: 0.1, shift: 185, value: Self.drive)
        if let result = DataAlignment.align(ecu, to: gps) {
            #expect(!result.isConfident, "trusted at \(result.offset) s over \(result.overlap) s")
        }
        // Allowed less, the same pair finds its 15 s.
        let lenient = try #require(DataAlignment.align(ecu, to: gps, minimumOverlap: 10))
        #expect(abs(lenient.offset - 185) < 0.15)
    }

    /// Two files that share exactly the minimum, 20 s at 10 Hz: the match is found and trusted, not
    /// refused for a sample lost to rounding.
    @Test func exactlyTheMinimumOfSharedDataIsEnough() throws {
        let gps = Self.session(.rpm, unit: .rpm, from: 0, to: 100, step: 0.1, value: Self.drive)
        // Its first 20 s are the reference's last 20 s; the rest runs on.
        let ecu = Self.session(.rpm, unit: .rpm, from: 0, to: 90, step: 0.1, shift: 79.9, value: Self.drive)
        let result = try #require(DataAlignment.align(ecu, to: gps))
        #expect(abs(result.offset - 79.9) < 0.15)
        // The overlap is the span shared, first sample to last: 201 samples are 20.0 s, not 20.1.
        #expect(abs(result.overlap - DataAlignment.defaultMinimumOverlap) < 1e-9)
        #expect(result.hasEnoughOverlap)
        #expect(result.isConfident)
        // Held to a tenth more, the same placement is refused. (A pair sharing 19.9 s is not the
        // test of it: the placement a sample away shares 20 s and reads the same, so it is found.)
        let stricter = DataAlignment.Result(
            offset: result.offset, role: .rpm, score: result.score, prominence: result.prominence,
            hasRival: result.hasRival, overlap: result.overlap, minimumOverlap: 20.1, begins: result.begins)
        #expect(!stricter.isConfident)
    }
}
