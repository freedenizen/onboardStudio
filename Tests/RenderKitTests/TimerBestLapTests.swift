import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import RenderKit

/// The timer's Best mode (#792): a new timer shows the session's best lap from the first frame, so
/// a video of that lap reads its own time; a timer saved before then shows the best lap so far.
@Suite("Timer's best lap")
struct TimerBestLapTests {
    static let session = CoachingTrackSession.session

    func timer(_ scope: BestLapScope) -> TimerRenderer {
        TimerRenderer(
            context: ObjectContext(
                objectID: DisplayObjectID(), frame: .full, opacity: 1, sampler: TelemetrySampler(session: Self.session),
                sync: .identity, cache: RenderCache()),
            params: TimerParams(mode: .bestLap, bestLap: scope))
    }

    func shown(_ scope: BestLapScope, at time: Double) -> (text: String, label: String) {
        let sample = TelemetrySampler(session: Self.session).sample(at: time)
        let timer = timer(scope)
        return (timer.readout(sample: sample, projectTime: time).text, timer.labelText(sample: sample))
    }

    @Test func aNewTimerShowsTheSessionsBestLap() throws {
        #expect(TimerParams().bestLap == .session)
        let best = try #require(LapDeltas.sessionBest(in: Self.session))
        let duration = try #require(best.duration)
        let time = TimeParsing.lapTimeString(duration, decimals: 2)
        let first = try #require(Self.session.laps.first)
        // On the best lap itself, before any lap is done, and after it: always that lap.
        for moment in [best.start + 1, first.start + 1, (best.end ?? best.start) + 1] {
            let reading = shown(.session, at: moment)
            #expect(reading.text == time, "at \(moment)")
            #expect(reading.label == "BEST \(best.number)", "at \(moment)")
        }
    }

    @Test func aSavedTimerShowsTheBestLapSoFar() throws {
        let best = try #require(LapDeltas.sessionBest(in: Self.session))
        let duration = try #require(best.duration)
        let earlier = Self.session.laps.filter { $0.isComplete && ($0.end ?? .infinity) <= best.start }
        try #require(!earlier.isEmpty, "the fixture's best lap is not its first")
        // On the best lap, the best of the laps before it — what puzzled whoever watched (#792).
        let during = shown(.soFar, at: best.start + 1)
        let before = try #require(earlier.min { ($0.duration ?? .infinity) < ($1.duration ?? .infinity) })
        #expect(during.label == "BEST \(before.number)")
        #expect(during.text == TimeParsing.lapTimeString(try #require(before.duration), decimals: 2))
        // Once it is done, it is the best.
        let after = shown(.soFar, at: (best.end ?? best.start) + 1)
        #expect(after.text == TimeParsing.lapTimeString(duration, decimals: 2))
        #expect(after.label == "BEST \(best.number)")
        // Before any lap is done, nothing.
        let first = try #require(Self.session.laps.first)
        #expect(shown(.soFar, at: first.start + 1).text == "--:--.--")
    }

    @Test func aTimerWithoutDataShowsNoTime() {
        let timer = TimerRenderer(
            context: ObjectContext(
                objectID: DisplayObjectID(), frame: .full, opacity: 1, sampler: nil, sync: .identity,
                cache: RenderCache()),
            params: TimerParams(mode: .bestLap))
        #expect(timer.readout(sample: nil, projectTime: 0).text == "--:--.--")
        #expect(timer.labelText(sample: nil) == "BEST")
    }
}
