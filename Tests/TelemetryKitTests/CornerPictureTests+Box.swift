import Foundation
import Testing

@testable import TelemetryKit

extension CornerPictureTests {
    // MARK: - A coarser GPS

    /// A session whose GPS is worse than the figure said of a good one has its own figure said, and no room.
    @Test func aCoarseGPSIsSaidInItsOwnFigure() throws {
        let edges = TrackModelTests.edges(of: .stadium())
        let fixture = try Fixture(.stadium(), aside: Self.wideOfTheApex(by: 5))
        let good = try fixture.picture(edges, gps: GPSQuality(rateHertz: 25, precisionMeters: 1.2))
        #expect(try good == fixture.picture(edges) && !good.room.isEmpty && !good.isCoarse)
        let fair = GPSQuality(rateHertz: 6, precisionMeters: 4.6, findings: [.init(.rate(hertz: 6, wanted: 10), .fair)])
        let coarse = try fixture.picture(edges, gps: fair)
        #expect(coarse.edges == good.edges && coarse.room.isEmpty && coarse.isCoarse)
        #expect(
            coarse.roadCaption(edges, format: Self.metric)
                == "The road's edges are drawn by hand; this session's GPS can put a line about 5 m off against them.")
        #expect(coarse.roadCaption(edges, format: Self.imperial)?.contains("about 15 ft off") == true)
        let help = coarse.help(edges, format: Self.metric)
        #expect(help.contains("places the car to about 5 m") && !help.contains("1 m"))
        let spoken = coarse.spokenRoad(edges, format: Self.metric)
        #expect(spoken.contains("about 5 m off") && !spoken.contains("This lap's line was"))
    }

    /// Rated poor, however fine its figure: the lines alone, and the help says why.
    @Test func aPoorGPSHasNoRoad() throws {
        let edges = TrackModelTests.edges(of: .stadium())
        let fixture = try Fixture(.stadium(), aside: Self.wideOfTheApex(by: 5))
        let poor = GPSQuality(rateHertz: 25, precisionMeters: 2, findings: [.init(.jumps(count: 9), .poor)])
        let (picture, bare) = (try fixture.picture(edges, gps: poor), try fixture.picture(nil, gps: poor))
        #expect(picture.isRoadLeftOut && !picture.hasRoad && picture.surface.isEmpty && picture.room.isEmpty)
        #expect(picture.lap == bare.lap && picture.bounds?.high == bare.bounds?.high && !bare.isRoadLeftOut)
        #expect(picture.roadCaption(edges, format: Self.metric) == nil)
        #expect(picture.spokenRoad(edges, format: Self.metric).isEmpty)
        #expect(picture.help(edges, format: Self.metric).contains("The road is not drawn"))
        #expect(!bare.help(nil, format: Self.metric).contains("The road is not drawn"))
    }

    /// Off in a field, how much road was left is nothing to say.
    @Test func noRoomIsSaidFarFromTheRoad() throws {
        let edges = TrackModelTests.edges(of: .stadium())
        let off = try Fixture(.stadium(), aside: Self.wideOfTheApex(by: 22)).picture(edges)
        #expect(off.hasRoad && !off.room.contains { $0.place == .apex }, "\(off.room)")
    }

    /// The first lap of the comparison, `metres` left of the others round the apex of the first bend.
    static func wideOfTheApex(by metres: Double) -> (Int, Double) -> Double {
        { lap, station in lap == 1 ? -metres * exp(-pow((station - 294) / 40, 2)) : 0 }
    }

    // MARK: - In its box

    @Test func theBoxIsFilledByOneScale() throws {
        let picture = try Fixture(.stadium()).picture(TrackModelTests.edges(of: .stadium()))
        let bounds = try #require(picture.bounds)
        let extent = bounds.high - bounds.low
        for size in [SIMD2(320.0, 200), SIMD2(200, 320), SIMD2(600, 200)] {
            let fit = try #require(picture.fit(in: size, padding: 14))
            let (low, high) = (fit.place(bounds.low), fit.place(bounds.high))
            // North up, inside the padding, in the middle, and touching it one way at least.
            #expect(low.y > high.y && abs(low.x + high.x - size.x) < 1e-6 && abs(low.y + high.y - size.y) < 1e-6)
            let room = SIMD2(low.x, high.y) - 14
            #expect(room.x > -1e-6 && room.y > -1e-6 && min(room.x, room.y) < 1e-6)
            #expect(abs((high.x - low.x) / extent.x - (low.y - high.y) / extent.y) < 1e-6)
        }
        #expect(CornerPicture.fit([[], []], in: SIMD2(320, 200), padding: 14) == nil)
    }

    /// The scale bar in the bottom corner is drawn over nothing.
    @Test func thePictureKeepsClearOfTheScaleBar() throws {
        let picture = try Fixture(.stadium()).picture(TrackModelTests.edges(of: .stadium()))
        let (size, bar) = (SIMD2(320.0, 200), SIMD2(100.0, 30))
        let turned: [(SIMD2<Double>) -> SIMD2<Double>] = [
            { $0 }, { SIMD2(-$0.y, $0.x) }, { -$0 }, { SIMD2($0.y, -$0.x) },
        ]
        for (turn, way) in turned.enumerated() {
            let lines = picture.everyLine.map { $0.map(way) }
            let fit = try #require(CornerPicture.fit(lines, in: size, padding: 14, clearing: bar))
            #expect(
                !lines.joined().map(fit.place).contains { $0.x < bar.x && $0.y > size.y - bar.y }, "turned \(turn)")
        }
    }

    /// Where the laps are cut, and not only how many there are: a line moved along the straight.
    @Test func lapsCutElsewhereAreAnotherReading() throws {
        let session = RacingLineCircuit.stadium().session(laps: 3)
        var moved = session
        moved.laps = session.laps.map {
            Lap(number: $0.number, start: $0.start + 1, end: $0.end.map { $0 + 1 }, isComplete: $0.isComplete)
        }
        #expect(session.lapsFingerprint == session.lapsFingerprint)
        #expect(moved.laps.count == session.laps.count && moved.duration == session.duration)
        #expect(moved.lapsFingerprint != session.lapsFingerprint)
        #expect(moved.lapCutsFingerprint != session.lapCutsFingerprint)
    }

    /// The laps ticked in Coaching's Data view are let go for another timing alone (#934).
    @Test func theSameLapsReadOtherwiseAreTheSameCuts() throws {
        let session = RacingLineCircuit.stadium().session(laps: 3)
        // Read with one more channel, which ends later; one lap left out, one no longer complete by its distance.
        let end = try #require(session.timeRange).upperBound
        let rpm = Channel(role: .rpm, name: "rpm", unit: .rpm, times: [0, end + 5], values: [1000, 1000])
        var other = TelemetrySession(
            info: session.info, channels: Array(session.channels.values) + [rpm], laps: session.laps)
        other.lapMarks = session.lapMarks.marking(session.laps[1], as: .other)
        let first = session.laps[0]
        other.laps[0] = Lap(number: first.number, start: first.start, end: first.end, isComplete: !first.isComplete)
        #expect(other.duration != session.duration && other.lapsFingerprint != session.lapsFingerprint)
        #expect(other.lapCutsFingerprint == session.lapCutsFingerprint)
    }
}
