import Foundation
import Testing

@testable import TelemetryKit

/// #753: the stretches of a session whose speeds and positions the Logbook's figures leave out,
/// and the readings taken around them. The Stat Card's numbers are not among them.
@Suite("Unsound GPS stretches (#753)")
struct UnsoundStretchesTests {
    typealias Gap = GPSQuality.Gap

    /// Speed readings 10 a second for 60 s: 20 m/s, 40 m/s from 20 s to 30 s.
    static func session(fastFrom start: Double = 20, to end: Double = 30) -> TelemetrySession {
        let times = (0..<600).map { Double($0) / 10 }
        let values = times.map { $0 >= start && $0 <= end ? 40.0 : 20 + $0 / 100 }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [Channel(role: .speed, name: "Speed", unit: .metersPerSecond, times: times, values: values)])
    }

    @Test func theStretchesAreTheFixlessOnesAndTheMarginAroundEachJump() {
        let stretches = GPSQuality.unsoundStretches(
            withoutFix: [Gap(start: 40, end: 42)], jumps: [10, 13, 50], margin: 2)
        // 8–12 and 11–15 overlap and are one; 40–42 is the file's; 48–52 the last jump's.
        #expect(stretches == [Gap(start: 8, end: 15), Gap(start: 40, end: 42), Gap(start: 48, end: 52)])
        #expect(GPSQuality.unsoundStretches(withoutFix: [], jumps: [], margin: 5).isEmpty)
        // A margin of zero still leaves the jump's own moment out, and nothing either side.
        #expect(GPSQuality.unsoundStretches(withoutFix: [], jumps: [10], margin: 0) == [Gap(start: 10, end: 10)])
        #expect(GPSQuality.Options().jumpMarginSeconds == 5)
    }

    @Test func theTopSpeedLeavesTheStretchesOut() {
        let session = Self.session()
        #expect(SessionStats.topSpeed(of: session, leavingOut: []) == 40)
        let top = SessionStats.topSpeed(of: session, leavingOut: [Gap(start: 19.95, end: 30.05)])
        #expect(top == 20 + 59.9 / 100)
        // All of it out: no top speed at all, rather than a made-up one.
        #expect(SessionStats.topSpeed(of: session, leavingOut: [Gap(start: -1, end: 100)]) == nil)
    }

    @Test func theStatCardStillReadsEverySample() {
        let session = Self.session()
        var measured = session
        measured.gpsQuality = GPSQuality(
            rateHertz: 10, precisionMeters: 1, unsoundStretches: [Gap(start: 19.95, end: 30.05)])
        #expect(measured.unsoundStretches.count == 1)
        // What a Stat Card in a project saved before #780 reads, unchanged by the stretches.
        #expect(SessionStats(session: measured).topSpeed == 40)
        let lap = Lap(number: 1, start: 0, end: 60, isComplete: true)
        #expect(SessionStats(lap: lap, in: measured).topSpeed == 40)
    }

    @Test func eachLapReadsItsSoundPartAndALapWhollyInsideHasNoRange() throws {
        let session = Self.session()
        let laps = [
            Lap(number: 1, start: 0, end: 25, isComplete: true),
            Lap(number: 2, start: 21, end: 29, isComplete: true),
            Lap(number: 3, start: 25, end: 60, isComplete: true),
        ]
        let stretches = [Gap(start: 19.95, end: 30.05)]
        let ranges = SessionStats.speedRanges(of: laps, in: session, leavingOut: stretches)
        let first = try #require(ranges[1])
        #expect(first.lowerBound == 20 && abs(first.upperBound - (20 + 19.9 / 100)) < 1e-12)
        #expect(ranges[2] == nil)
        let third = try #require(ranges[3])
        #expect(abs(third.lowerBound - (20 + 30.1 / 100)) < 1e-12 && abs(third.upperBound - (20 + 59.9 / 100)) < 1e-12)
        // With nothing left out, the same as the reading before #753.
        #expect(
            SessionStats.speedRanges(of: laps, in: session, leavingOut: [])
                == SessionStats.speedRanges(of: laps, in: session))
        #expect(SessionStats.speedRanges(of: laps, in: session)[2] == 40...40)
    }

    @Test func thePathBridgesALeftOutStretchWithAStraightLine() throws {
        // Due east along the equator, 10 m a second, and a stretch whose positions leap north.
        let times = (0..<100).map(Double.init)
        let metresPerDegree = 111_195.0
        let longitudes = times.map { $0 * 10 / metresPerDegree }
        let latitudes = times.map { $0 >= 40 && $0 <= 49 ? ($0.truncatingRemainder(dividingBy: 2) == 0 ? 0.01 : 0) : 0 }
        let latitude = Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: latitudes)
        let longitude = Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: longitudes)
        let all = try #require(DerivedChannels.pathLength(latitude: latitude, longitude: longitude, leavingOut: []))
        let derived = try #require(DerivedChannels.distance(latitude: latitude, longitude: longitude))
        #expect(abs(all - (derived.values.last ?? 0)) < 1e-6, "the same sum as the derived channel")
        #expect(all > 10_000, "the leaps")
        let sound = try #require(
            DerivedChannels.pathLength(latitude: latitude, longitude: longitude, leavingOut: [Gap(start: 40, end: 49)]))
        #expect(abs(sound - 990) < 1, "39 s, the straight line from 39 s to 50 s, 49 s: 99 s at 10 m/s")
        // The bridge is 110 m in 11 s: a car that does 10.1 m/s could have covered it, one that
        // does 9.9 could not, and then it counts nothing.
        let coverable = try #require(
            DerivedChannels.pathLength(
                latitude: latitude, longitude: longitude, leavingOut: [Gap(start: 40, end: 49)], fastestBridge: 10.1))
        #expect(abs(coverable - sound) < 1e-9)
        let uncoverable = try #require(
            DerivedChannels.pathLength(
                latitude: latitude, longitude: longitude, leavingOut: [Gap(start: 40, end: 49)], fastestBridge: 9.9))
        #expect(abs(uncoverable - 880) < 1, "the bridge left out")
        // Steps between neighbouring positions are never judged: with no stretch, every leap counts.
        #expect(
            DerivedChannels.pathLength(latitude: latitude, longitude: longitude, leavingOut: [], fastestBridge: 1)
                == all)
    }

    @Test func aStretchWithNoSampleInsideStillMakesItsStepABridge() throws {
        // A jump's own moment, between two samples: the step across it is a bridge, judged.
        let times: [Double] = [0, 1, 2, 3]
        let longitudes = [0, 10, 1_010, 1_020].map { $0 / 111_195.0 }
        let latitude = Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: [0, 0, 0, 0])
        let longitude = Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: longitudes)
        let path = try #require(
            DerivedChannels.pathLength(
                latitude: latitude, longitude: longitude, leavingOut: [Gap(start: 1.5, end: 1.5)], fastestBridge: 20))
        #expect(abs(path - 20) < 0.01, "10 m, the 1 km leap left out, 10 m")
    }

    @Test func aReadingKeptBeforeHasNoStretches() throws {
        // As a build before #753 wrote it: no stretches, no word of where its distance came from.
        let json = """
            {"rateHertz": 10, "dropouts": [], "jumps": [12.5], "longLaps": [], "precisionMeters": 1.2,
             "findings": [{"issue": {"jumps": {"count": 1}}, "rating": 1}]}
            """
        let old = try JSONDecoder().decode(GPSQuality.self, from: Data(json.utf8))
        #expect(old.jumps == [12.5] && old.unsoundStretches.isEmpty && !old.distanceFromPositions)
        #expect(old.leftOutMessage == nil, "its figures were read from every sample")
        var now = old
        now.unsoundStretches = [Gap(start: 7.5, end: 17.5)]
        now.distanceFromPositions = true
        #expect(try JSONDecoder().decode(GPSQuality.self, from: JSONEncoder().encode(now)) == now)
    }

    @Test func theGPSLineSaysWhatTheFiguresLeaveOut() {
        var gps = GPSQuality(rateHertz: 10, precisionMeters: 1)
        #expect(gps.leftOutMessage == nil)
        gps.unsoundStretches = [Gap(start: 1, end: 2)]
        #expect(gps.leftOutMessage?.hasPrefix("Top speed is read without the stretches") == true)
        gps.distanceFromPositions = true
        let sentence = "Top speed and distance are read without the stretches where the GPS had no proper fix"
        #expect(gps.leftOutMessage == sentence + " or a position jumped.")
        // Not a finding: the rating is what it was.
        #expect(gps.rated(with: .init()).findings.isEmpty && gps.rating == .good)
    }

    @Test func aDerivedChannelReplacedIsTheFilesOwn() {
        var session = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [])
        let distance = Channel(role: .distance, name: "d", unit: .meters, times: [0, 1], values: [0, 5])
        session.addDerivedFromPositions(distance)
        #expect(session.isDerivedFromPositions(.distance))
        session.add(distance)
        #expect(!session.isDerivedFromPositions(.distance))
        session.addDerivedFromPositions(distance)
        session.remove(.distance)
        #expect(!session.isDerivedFromPositions(.distance))
    }
}
