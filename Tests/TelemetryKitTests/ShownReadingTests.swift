import Foundation
import Testing

@testable import TelemetryKit

/// #780: what a project shows of speed through the stretches where the GPS was unsound. A short
/// stretch is bridged from the sound readings either side; a longer one has no reading.
@Suite("Speed shown around unsound GPS (#780)")
struct ShownReadingTests {
    typealias Gap = GPSQuality.Gap

    /// Speed ten readings a second for 60 s, rising 1 m/s a second from 20, reading 99 inside
    /// each of `bad` as a receiver without a fix reports it.
    static func session(bad: [Gap]) -> TelemetrySession {
        let times = (0..<600).map { Double($0) / 10 }
        let values = times.map { time in bad.contains { $0.start <= time && time <= $0.end } ? 99 : 20 + time }
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(role: .speed, name: "Speed", unit: .metersPerSecond, times: times, values: values),
                Channel(role: .rpm, name: "RPM", unit: .rpm, times: times, values: times.map { 3000 + $0 }),
            ])
        session.gpsQuality = GPSQuality(rateHertz: 10, precisionMeters: 1, unsoundStretches: bad)
        return session
    }

    static func shown(bad: [Gap], bridge: Double = ShownReading.defaultBridgeSeconds) -> TelemetrySession {
        var session = session(bad: bad)
        session.leaveOutUnsound(of: [.speed], bridgingUpTo: bridge)
        return session
    }

    @Test func theBridgeIsThreeSecondsByDefault() {
        #expect(ShownReading.defaultBridgeSeconds == 3)
    }

    @Test func aStretchAsLongAsTheBridgeIsBridged() throws {
        // 10.05…13.05: the last sound reading before is 10.0 (30 m/s), the first after 13.1 (33.1).
        let session = Self.shown(bad: [Gap(start: 10.05, end: 13.05)])
        let sampler = TelemetrySampler(session: session)
        let shown = try #require(session.shownReadings[.speed])
        #expect(shown.noReading.isEmpty)
        let middle = try #require(sampler.value(of: .speed, at: 11.55))
        #expect(abs(middle - (30 + (20 + 13.1 - 30) * 1.55 / 3.1)) < 1e-9, "straight across, not 99")
        #expect(sampler.sample(at: 12)[.speed] != 99)
        // Outside the stretch, the readings as recorded.
        #expect(sampler.value(of: .speed, at: 5) == 25)
        #expect(sampler.value(of: .speed, at: 20) == 40)
    }

    @Test func aStretchLongerThanTheBridgeHasNoReading() throws {
        let session = Self.shown(bad: [Gap(start: 10.05, end: 13.06)])
        let sampler = TelemetrySampler(session: session)
        #expect(session.shownReadings[.speed]?.noReading == [Gap(start: 10.05, end: 13.06)])
        #expect(sampler.value(of: .speed, at: 10.05) == nil, "from its start")
        #expect(sampler.value(of: .speed, at: 11.5) == nil)
        #expect(sampler.value(of: .speed, at: 13.06) == nil, "to its end")
        #expect(sampler.sample(at: 11.5)[.speed] == nil)
        #expect(sampler.sample(at: 11.5)[.rpm] == 3011.5, "other channels read on")
        #expect(sampler.value(of: .speed, at: 10) == 30)
        #expect(sampler.value(of: .speed, at: 13.1) == 20 + 13.1)
    }

    @Test func theBridgeIsAParameter() {
        let bad = [Gap(start: 10.05, end: 11.05)]
        #expect(TelemetrySampler(session: Self.shown(bad: bad, bridge: 1)).value(of: .speed, at: 10.5) != nil)
        #expect(TelemetrySampler(session: Self.shown(bad: bad, bridge: 0.5)).value(of: .speed, at: 10.5) == nil)
        // No bridge at all: every stretch shows no reading.
        #expect(TelemetrySampler(session: Self.shown(bad: bad, bridge: 0)).value(of: .speed, at: 10.5) == nil)
    }

    @Test func aShortStretchWithNothingSoundOnOneSideHasNoReading() {
        let session = Self.shown(bad: [Gap(start: -1, end: 1.05), Gap(start: 58.05, end: 70)])
        let sampler = TelemetrySampler(session: session)
        #expect(sampler.value(of: .speed, at: 0.5) == nil, "nothing to bridge from")
        #expect(sampler.value(of: .speed, at: 59) == nil, "nothing to bridge to")
        #expect(sampler.value(of: .speed, at: 30) == 50)
    }

    @Test func withNothingUnsoundEveryReadingIsShownAsBefore() {
        var session = Self.session(bad: [])
        session.leaveOutUnsound(of: [.speed], bridgingUpTo: 3)
        #expect(session.shownReadings.isEmpty)
        #expect(session.leavesOutUnsoundSpeed)
        // A stretch the speed never reaches changes nothing either.
        var beyond = Self.session(bad: [])
        beyond.gpsQuality = GPSQuality(rateHertz: 10, precisionMeters: 1, unsoundStretches: [Gap(start: 90, end: 99)])
        beyond.leaveOutUnsound(of: [.speed], bridgingUpTo: 3)
        #expect(beyond.shownReadings.isEmpty)
        let sampler = TelemetrySampler(session: session)
        for time in stride(from: -1.0, through: 61, by: 0.37) {
            #expect(sampler.value(of: .speed, at: time) == session[.speed]?.value(at: time))
        }
    }

    @Test func aSessionNotAskedShowsEveryReading() {
        let session = Self.session(bad: [Gap(start: 10.05, end: 20)])
        #expect(session.shownReadings.isEmpty && !session.leavesOutUnsoundSpeed)
        #expect(session.speedLeftOut.isEmpty)
        #expect(TelemetrySampler(session: session).value(of: .speed, at: 15) == 99)
    }

    @Test func replacingTheChannelTakesItsShownReadingOut() {
        var session = Self.shown(bad: [Gap(start: 10.05, end: 20)])
        #expect(session.shownReadings[.speed] != nil)
        session.add(Channel(role: .speed, name: "Speed", unit: .metersPerSecond, times: [0, 60], values: [1, 1]))
        #expect(session.shownReadings[.speed] == nil)
        #expect(TelemetrySampler(session: session).value(of: .speed, at: 15) == 1)
    }

    /// The Stat Card's top speed (#780): the highest sound reading when the project leaves the
    /// stretches out, the raw maximum when it was saved before.
    @Test func theStatCardsTopSpeedLeavesTheStretchesOutWhenAsked() {
        let bad = [Gap(start: 10.05, end: 13.06)]
        let lap = Lap(number: 1, start: 0, end: 30, isComplete: true)
        let saved = Self.session(bad: bad)
        #expect(SessionStats(session: saved, leavingOut: saved.speedLeftOut).topSpeed == 99)
        #expect(SessionStats(lap: lap, in: saved, leavingOut: saved.speedLeftOut).topSpeed == 99)
        let new = Self.shown(bad: bad)
        #expect(new.speedLeftOut == bad)
        #expect(SessionStats(session: new, leavingOut: new.speedLeftOut).topSpeed == 20 + 59.9)
        #expect(SessionStats(lap: lap, in: new, leavingOut: new.speedLeftOut).topSpeed == 50)
        // The old initialisers are the new ones with nothing left out.
        #expect(SessionStats(session: new) == SessionStats(session: new, leavingOut: []))
        #expect(SessionStats(lap: lap, in: new) == SessionStats(lap: lap, in: new, leavingOut: []))
    }

    @Test func theSpeedAgainstAnotherLapHasNoReadingWhereSpeedHasNone() {
        var session = Self.shown(bad: [Gap(start: 40.05, end: 45)])
        session.add(
            Channel(
                role: .distance, name: "Distance", unit: .meters, times: (0..<600).map { Double($0) / 10 },
                values: (0..<600).map { Double($0) * 3 }))
        session.laps = [
            Lap(number: 1, start: 0, end: 20, isComplete: true), Lap(number: 2, start: 20, end: 40, isComplete: true),
            Lap(number: 3, start: 40, end: 59.9, isComplete: true),
        ]
        #expect(LapComparison.speedDelta(at: 42, session: session, reference: .previous) == nil)
        #expect(LapComparison.speedDelta(at: 50, session: session, reference: .previous) != nil)
    }
}
