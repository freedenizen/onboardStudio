import Foundation
import ProjectModel
import Testing

@testable import MediaKit
@testable import TelemetryKit

/// Invented track sessions for the motion match (#860): laps of one made-up circuit, driven a little
/// differently each time, between an out-lap and an in-lap. Nothing here is measured.
enum InventedSessions {
    /// A deterministic stream of numbers in −1…1, so every run invents the same sessions.
    struct Noise {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53) * 2 - 1
        }
    }

    /// The made-up circuit's speed through one lap, m/s, at `phase` 0…1: two straights, a hairpin
    /// and some quicker bends.
    static func lapSpeed(_ phase: Double) -> Double {
        let p = 2 * Double.pi * phase
        return 38 + 12 * sin(p) + 7 * sin(3 * p + 1) + 4 * sin(7 * p + 2)
    }

    /// One session's speed at `rate` Hz: parked in the paddock for a few minutes, an out-lap, `laps` laps of about `lapTime`
    /// seconds each a little different, a slow in-lap and parked again. `seed` decides how long the
    /// car sat and how each lap differs, so two seeds are two sessions of the same car at the same
    /// circuit.
    static func speeds(seed: UInt64, laps: Int, lapTime: Double = 90, rate: Double) -> [Double] {
        var noise = Noise(state: seed)
        var values: [Double] = []
        let parked = 240 + 60 * noise.next()
        let outLap = 150 + 30 * noise.next()
        func hold(_ seconds: Double, _ speed: (Double) -> Double) {
            let count = Int(seconds * rate)
            for index in 0..<count { values.append(max(0, speed(Double(index) / Double(count)))) }
        }
        hold(parked) { _ in 0 }
        let outFactor = 0.55 + 0.1 * noise.next()
        hold(outLap) { phase in min(phase * 8, 1) * outFactor * lapSpeed(phase) }
        for _ in 0..<laps {
            let time = lapTime * (1 + 0.03 * noise.next())
            let pace = 1 + 0.04 * noise.next()
            let wobble = noise.next()
            hold(time) { phase in pace * lapSpeed(phase) + 2 * wobble * sin(2 * Double.pi * phase * 5) }
        }
        let inFactor = 0.5 + 0.1 * noise.next()
        hold(lapTime * 1.6) { phase in inFactor * lapSpeed(phase) * min((1 - phase) * 8, 1) }
        hold(parked) { _ in 0 }
        return values.map { $0 + 0.8 * noise.next() }
    }

    /// The camera's loudness for a stretch of `speeds`: engine and wind rise with speed, in
    /// decibels, with a little noise of their own.
    static func loudness(of speeds: ArraySlice<Double>, seed: UInt64) -> [Double] {
        var noise = Noise(state: seed)
        return speeds.map { -60 + 30 * log10(1 + $0) + 1.5 * noise.next() }
    }
}

@Suite("A motion match is good only when it beats its rivals (#860)")
struct MotionSyncRivalTests {
    /// Samples a second: fewer than the app's ten, for speed; the match is the same.
    static let rate = 5.0

    /// The camera started `cameraStart` seconds into session `seed` and ran for `length` seconds.
    static func video(ofSession seed: UInt64, laps: Int, from cameraStart: Double, for length: Double) -> [Double] {
        let speeds = InventedSessions.speeds(seed: seed, laps: laps, rate: rate)
        let first = Int(cameraStart * rate)
        return InventedSessions.loudness(of: speeds[first..<min(speeds.count, first + Int(length * rate))], seed: 99)
    }

    static func match(_ video: [Double], against seed: UInt64, laps: Int) -> MotionSync.Suggestion? {
        let signal = MotionSync.MotionSignal(
            start: 0, values: InventedSessions.speeds(seed: seed, laps: laps, rate: rate), channel: "speed")
        return MotionSync.match(
            energy: video, videoStart: 0, videoSync: .identity, signal: signal, source: "audio loudness",
            options: MotionSync.Options(rate: rate))
    }

    @Test func theVideosOwnLogIsMatchedAndCalledGood() throws {
        // The camera started 30 s into the session and ran to its end: the whole drive.
        let video = Self.video(ofSession: 1, laps: 9, from: 30, for: 1_200)
        let suggestion = try #require(Self.match(video, against: 1, laps: 9))
        #expect(abs(suggestion.offset - 30) < 1, "offset \(suggestion.offset)")
        #expect(suggestion.hasRival)
        // Corner by corner, the second look finds the same placement, well clear of any other.
        #expect(suggestion.secondLook.agrees)
        #expect(suggestion.secondLook.prominence >= MotionSync.defaultMargin, "\(suggestion.secondLook)")
        #expect(suggestion.isConvincing, "score \(suggestion.score) prominence \(suggestion.prominence)")
        #expect(suggestion.sentence(.none).hasSuffix(": a good match."))
    }

    @Test func anotherSessionOfTheSameShapeIsNotCalledGood() throws {
        // The same car at the same circuit, other sessions of a few laps more or fewer. The video's
        // loudness is mostly the car parked or on track, which every one of them lays over it well.
        let video = Self.video(ofSession: 1, laps: 9, from: 30, for: 1_200)
        var calledGoodBefore = 0
        for (other, laps): (UInt64, Int) in [(2, 9), (3, 8), (4, 10), (5, 11), (6, 7)] {
            let suggestion = try #require(Self.match(video, against: other, laps: laps))
            if Self.calledGoodBefore860(suggestion) { calledGoodBefore += 1 }
            #expect(!suggestion.isConvincing, "session \(other): \(suggestion)")
            #expect(!suggestion.sentence(.none).contains("good match"))
        }
        // What the status line used to say of them (#860): a good match, on the correlation alone.
        #expect(calledGoodBefore >= 3, "\(calledGoodBefore)")
    }

    /// The rule before #860: a strong correlation alone, or a moderate one clear of its rival.
    static func calledGoodBefore860(_ suggestion: MotionSync.Suggestion) -> Bool {
        suggestion.score >= 0.8 || (suggestion.score >= 0.5 && suggestion.prominence >= 0.25)
    }

    /// A clip about as long as its log: every placement tried lies within `rivalDistance` of the
    /// best, so neither look has a rival to beat.
    static func shortMatch(clipOf seed: UInt64, against logSeed: UInt64) -> MotionSync.Suggestion? {
        // Fifty seconds of a lap, and a log of fifty-two around them.
        let video = Self.video(ofSession: seed, laps: 9, from: 600, for: 50)
        let log = InventedSessions.speeds(seed: logSeed, laps: 9, rate: rate)
        let first = Int(598 * rate)
        let signal = MotionSync.MotionSignal(
            start: 598, values: Array(log[first..<first + Int(52 * rate)]), channel: "speed")
        return MotionSync.match(
            energy: video, videoStart: 0, videoSync: .identity, signal: signal, source: "audio loudness",
            options: MotionSync.Options(rate: rate))
    }

    @Test func aClipAsLongAsItsOwnLogStillLinesUp() throws {
        // Before the rule allowed for it, no rival meant no good match, and a clip given to its own
        // session was not lined up with it at all (`ClipPlacing.place` keeps only a good match).
        let own = try #require(Self.shortMatch(clipOf: 1, against: 1))
        #expect(!own.hasRival && !own.secondLook.hasRival)
        #expect(abs(own.offset - 600) < 1, "offset \(own.offset)")
        #expect(own.isConvincing, "\(own)")
        // Other sessions' logs of that length fail on the correlation or on the second look.
        for other: UInt64 in [2, 3, 4, 5] {
            let wrong = try #require(Self.shortMatch(clipOf: 1, against: other))
            #expect(!wrong.isConvincing, "session \(other): \(wrong)")
        }
    }

    @Test func withoutARivalAStrongCorrelationNeedsASecondLookThatAgrees() {
        func alone(score: Double, agrees: Bool) -> MotionSync.Suggestion {
            MotionSync.Suggestion(
                sync: .identity, offset: 0, score: score, prominence: 1, channel: "speed", source: "audio loudness",
                hasRival: false, secondLook: .init(agrees: agrees, score: 0.5, prominence: 0, hasRival: false))
        }
        #expect(alone(score: 0.95, agrees: true).isConvincing)
        #expect(!alone(score: 0.95, agrees: false).isConvincing)
        // A moderate correlation has no rival to be clear of, so it is not enough.
        #expect(!alone(score: 0.7, agrees: true).isConvincing)
    }

    @Test func theSecondLookMustAgreeAndStandClearByTheMargin() {
        func suggestion(
            score: Double = 0.9, prominence: Double = 0.05, secondLook: MotionSync.SecondLook,
            margin: Double = MotionSync.defaultMargin
        )
            -> MotionSync.Suggestion
        {
            MotionSync.Suggestion(
                sync: .identity, offset: 0, score: score, prominence: prominence, channel: "speed",
                source: "audio loudness", secondLook: secondLook, margin: margin)
        }
        let clear = MotionSync.SecondLook(agrees: true, score: 0.4, prominence: 0.6)
        // A strong correlation is good when the second look agrees, however close its own rival.
        #expect(suggestion(secondLook: clear).isConvincing)
        // Not when the second look finds another placement: another session's laps.
        #expect(!suggestion(secondLook: .init(agrees: false, score: 0.4, prominence: 0.6)).isConvincing)
        // Nor when it agrees but does not stand clear by the margin, which is a parameter.
        let close = MotionSync.SecondLook(agrees: true, score: 0.4, prominence: 0.2)
        #expect(!suggestion(secondLook: close).isConvincing)
        #expect(suggestion(secondLook: close, margin: 0.15).isConvincing)
        // A moderate correlation still has to clear its own rival by a quarter.
        #expect(!suggestion(score: 0.6, prominence: 0.2, secondLook: clear).isConvincing)
        #expect(suggestion(score: 0.6, prominence: 0.3, secondLook: clear).isConvincing)
    }
}

@Suite("What the status line says when the clocks disagree (#860)")
struct MotionSyncDoubtTests {
    static let videoSession = (id: UUID(), title: "Stadium, 3 May 2026, Test Car")
    static let gps = TimestampSync.goProGPSClock

    static func sentence(_ doubt: MotionSync.Doubt, isConvincing: Bool = true) -> String {
        MotionSync.Suggestion.sentence(
            source: "audio loudness", channel: "speed", isConvincing: isConvincing, doubt: doubt)
    }

    @Test func clocksCloseOrUnknownLeaveTheSentenceAsItWas() {
        for gpsClock in [true, false] {
            #expect(
                MotionSync.doubt(gap: nil, gpsClock: gpsClock, videoSession: Self.videoSession, fileSession: UUID())
                    == .none)
            #expect(
                MotionSync.doubt(gap: 120, gpsClock: gpsClock, videoSession: Self.videoSession, fileSession: UUID())
                    == .none)
        }
        #expect(
            MotionSync.doubt(gap: 120, farApart: 60, gpsClock: false, videoSession: nil, fileSession: nil)
                == .cameraClock(gap: 120))
    }

    @Test func aClockSomeoneSetsFarApartWithNothingElseKnownSaysTheCameraClockDisagrees() {
        let doubt = MotionSync.doubt(gap: 7_200, gpsClock: false, videoSession: nil, fileSession: UUID())
        #expect(doubt == .cameraClock(gap: 7_200))
        #expect(
            Self.sentence(doubt)
                == "Lined up the video and the data by the video's sound and the car's speed: a good match, though the "
                + "camera's clock puts the video 2 hours after the log ends.")
        let weak = Self.sentence(.cameraClock(gap: -90_000), isConvincing: false)
        #expect(weak.contains("the match is weak and the camera's clock puts the video 1 day, 1 hour before the log"))
        #expect(weak.hasSuffix("check it with Synchronize with Video…"))
        #expect(MotionSync.undoName(for: doubt) == "Auto-Sync by Motion")
    }

    @Test func aClockSomeoneSetsAndTheLogbooksOwnSessionForTheVideoIsNoDoubt() {
        let doubt = MotionSync.doubt(
            gap: 7_200, gpsClock: false, videoSession: Self.videoSession, fileSession: Self.videoSession.id)
        #expect(doubt == .none)
    }

    @Test func anotherSessionsFileIsAskedAboutAndNeverCalledGood() {
        let doubt = MotionSync.doubt(gap: 7_200, gpsClock: false, videoSession: Self.videoSession, fileSession: UUID())
        #expect(doubt == .askWhose(gap: 7_200, byGPSClock: false, clipOf: Self.videoSession.title))
        for isConvincing in [true, false] {
            let sentence = Self.sentence(doubt, isConvincing: isConvincing)
            #expect(sentence.hasPrefix("This file was recorded 2 hours before the video"))
            #expect(sentence.contains("a clip of Stadium, 3 May 2026, Test Car: is it this video's data?"))
            #expect(sentence.contains("Undo takes it back."))
            #expect(!sentence.contains("good match"))
            #expect(sentence.contains("the match is weak") == !isConvincing)
        }
        #expect(MotionSync.undoName(for: doubt) == "Line Up Data from Another Session")
    }

    /// Two sessions of one car at one circuit can sound alike; a GPS clock that puts the video an
    /// hour from the log is not a camera's clock someone forgot to set, so the file is in doubt.
    @Test func aGPSClockFarApartAlwaysAsksWhetherTheLogbookKnowsTheVideoOrNot() {
        let alone = MotionSync.doubt(gap: 3_600, gpsClock: true, videoSession: nil, fileSession: nil)
        #expect(alone == .askWhose(gap: 3_600, byGPSClock: true, clipOf: nil))
        #expect(
            Self.sentence(alone)
                == "By the video's GPS clock this file was recorded 1 hour before the video: is it this video's data? "
                + "Lined up by the video's sound and the car's speed for now; Undo takes it back.")
        #expect(MotionSync.undoName(for: alone) == "Line Up Data from Another Session")

        let known = MotionSync.doubt(
            gap: -5_400, gpsClock: true, videoSession: Self.videoSession, fileSession: UUID())
        #expect(known == .askWhose(gap: -5_400, byGPSClock: true, clipOf: Self.videoSession.title))
        let weak = Self.sentence(known, isConvincing: false)
        #expect(
            weak
                == "By the video's GPS clock this file was recorded 1 hour, 30 minutes after the video, which the "
                + "Logbook has as a clip of Stadium, 3 May 2026, Test Car: is it this video's data? Lined up by the "
                + "video's sound and the car's speed for now, and the match is weak; Undo takes it back.")

        // Even when the Logbook keeps the video with the file's own session, the GPS clock is asked
        // about; the session is not named, as it is the file's.
        let same = MotionSync.doubt(
            gap: 3_600, gpsClock: true, videoSession: Self.videoSession, fileSession: Self.videoSession.id)
        #expect(same == .askWhose(gap: 3_600, byGPSClock: true, clipOf: nil))
        for doubt in [alone, known, same] { #expect(!Self.sentence(doubt).contains("good match")) }
    }

    @Test func theGPSClockIsTheOneTimestampSyncNames() {
        #expect(Self.gps == "GoPro GPS clock")
    }
}
