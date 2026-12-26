import Foundation
import Testing

@testable import TelemetryKit

/// #1002: a RaceChrono session that was stopped and resumed is one file with a recording for each
/// time it ran. The lap being driven at each stop was never finished, and a project saved by a
/// build that read only the first recording goes on reading only that.
@Suite("A file recorded in more than one stretch (#1002)")
struct ResumedRecordingTests {
    /// Two recordings, 0–10 s and 100–110 s, a sample a second, with nothing between them.
    func table(markers: [RawLapMarker]) -> RawTable {
        let times = Array(stride(from: 0.0, through: 10, by: 1)) + Array(stride(from: 100.0, through: 110, by: 1))
        var table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [RawColumn(name: "RPM", suggestedRole: .rpm, values: times.map { 3_000 + $0 })],
            lapMarkers: markers)
        table.recordings = [0...10, 100...110]
        return table
    }

    func laps(_ table: RawTable) -> [String] {
        SessionBuilder.build(table).laps.map {
            "\($0.number): \($0.start)–\($0.end.map { "\($0)" } ?? "?") \($0.isComplete ? "complete" : "partial")"
        }
    }

    /// Lap 1 is timed, lap 2 is cut short by the stop at 10 s; lap 3 is timed after the resume.
    static let resumed = [
        RawLapMarker(number: 1, time: 5, start: 2),
        RawLapMarker(number: 2, time: 10, start: 5, isComplete: false),
        RawLapMarker(number: 3, time: 106, start: 102),
    ]

    @Test func aLapTheStopCutShortIsListedUnfinished() {
        #expect(
            laps(table(markers: Self.resumed)) == [
                "1: 2.0–5.0 complete", "2: 5.0–10.0 partial", "3: 102.0–106.0 complete", "4: 106.0–110.0 partial",
            ])
    }

    /// The lap still being driven at the end of the data begins where the last one finished. One
    /// that ended with its recording did not end at the line, so nothing begins there: without
    /// this the minutes in the paddock and the whole of the next recording were a lap.
    @Test func noLapBeginsWhereAnUnfinishedOneStopped() {
        let stoppedForGood = Array(Self.resumed.prefix(2))
        #expect(laps(table(markers: stoppedForGood)) == ["1: 2.0–5.0 complete", "2: 5.0–10.0 partial"])
    }

    @Test func aMarkerIsAFinishedLapUnlessItSaysOtherwise() {
        #expect(RawLapMarker(number: 1, time: 5).isComplete)
        #expect(RawLapMarker(number: 1, time: 5, start: 2).isComplete)
    }

    // MARK: - As a build before read it

    @Test func theFirstRecordingAloneIsWhatAnEarlierBuildRead() throws {
        let earlier = table(markers: Self.resumed).readAsFirstRecording()
        #expect(earlier.times == Array(stride(from: 0.0, through: 10, by: 1)))
        #expect(earlier.columns.map(\.values.count) == [11])
        #expect(earlier.columns.first?.values.last == 3_010)
        #expect(earlier.recordings.isEmpty)
        // Those builds listed every lap the file timed, the later recordings' with nothing under
        // them, and never the lap a stop cut short.
        #expect(earlier.lapMarkers.map(\.number) == [1, 3])
        #expect(laps(earlier) == ["1: 2.0–5.0 complete", "3: 102.0–106.0 complete"])
    }

    @Test func aFileRecordedInOneGoIsReadAsItIs() {
        var whole = table(markers: Self.resumed)
        whole.recordings = []
        #expect(whole.readAsFirstRecording().times == whole.times)
        #expect(whole.readAsFirstRecording().lapMarkers == whole.lapMarkers)
    }
}
