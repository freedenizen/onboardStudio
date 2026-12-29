import Foundation
import Testing

@testable import TelemetryKit

/// #935 leaves a video as it was: what one that resamples and smooths its data reads of the invented drive, in the
/// numbers the build before gave.
@Suite("A video that smooths its data reads it as it did (#935)")
struct VideoReadingTests {
    static func session(speed: Bool) -> TelemetrySession {
        SessionBuilder.build(
            RecordedTimingTests.table(speed: speed),
            options: SessionBuilder.Options(
                resampleHertz: 7, smoothingSeconds: 1.5, finishLine: RecordedTimingTests.line(0, halfWidth: 20),
                sectorMode: .equalDistance(count: 3)))
    }

    /// Of everything a video draws of it, rounded far below what is drawn.
    static func figures(_ session: TelemetrySession) -> [Double] {
        func mean(_ role: ChannelRole) -> Double {
            guard let values = session[role]?.values, !values.isEmpty else { return -1 }
            return values.reduce(0, +) / Double(values.count)
        }
        let laps: [Double] = session.laps.flatMap { [$0.start, $0.end ?? -1] }
        let channels: [Double] = [
            Double(session[.speed]?.count ?? 0), mean(.speed), mean(.heading), mean(.distance), mean(.lapDelta),
            (mean(.latitude) - 37.5) * 1e5, (mean(.longitude) + 122) * 1e5,
        ]
        return laps + channels + [session.sectors?.theoreticalLapTime ?? -1]
    }

    /// Taken from the build before this change, with this file and nothing else added to it.
    @Test(arguments: [true, false]) func itReadsWhatItDid(speed: Bool) {
        let before = [
            0, 0.71491, 0.71491, 39.66399, 39.66399, 78.7702, 78.7702, 118.03485, 118.03485, 157.45858, 157.45858,
            197.04366, 197.04366, 236.79109, 236.79109, 239.28571, 1676, speed ? 22.1609 : 21.88045, 178.69985,
            2614.48924, 0.19548, -8.91986, 0.55613, 38.94908,
        ]
        let now = Self.figures(Self.session(speed: speed))
        #expect(now.count == before.count)
        for (now, before) in zip(now, before) { #expect(abs(now - before) < 2e-5) }
    }
}
