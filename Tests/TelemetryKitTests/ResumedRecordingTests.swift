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

    // MARK: - Timed from a start/finish line

    /// Laps of a session of 110 s from the times its line was crossed.
    func timed(_ crossings: [Double], ignoreFirst: Int = 0, recordings: [ClosedRange<Double>]) -> [String] {
        LapDetector.laps(
            from: crossings.map { LapDetector.Crossing(time: $0, headingDegrees: 90) }, ignoreFirst: ignoreFirst,
            sessionStart: 0, sessionEnd: 110, recordings: recordings
        ).map { "\($0.number): \($0.start)–\($0.end.map { "\($0)" } ?? "?") \($0.isComplete ? "complete" : "partial")" }
    }

    static let twoOutings: [ClosedRange<Double>] = [0...10, 100...110]

    /// Timed across the stop, the lap begun at 8 s ended at 103 s: a lap of a minute and a half
    /// with the paddock in it, and the longest of the day, so every real lap was a short one.
    @Test func noLapTimedFromALineRunsFromOneRecordingIntoTheNext() {
        #expect(
            timed([2, 5, 8, 103, 107], recordings: Self.twoOutings) == [
                "0: 0.0–2.0 partial", "1: 2.0–5.0 complete", "2: 5.0–8.0 complete", "3: 8.0–10.0 partial",
                "4: 103.0–107.0 complete", "5: 107.0–110.0 partial",
            ])
    }

    /// The step from where one recording stopped to where the next began is no driving, and a
    /// line it happens to cut was not crossed.
    @Test func aCrossingBetweenTwoRecordingsIsNone() {
        #expect(
            timed([2, 5, 55, 103, 107], recordings: Self.twoOutings) == [
                "0: 0.0–2.0 partial", "1: 2.0–5.0 complete", "2: 5.0–10.0 partial", "3: 103.0–107.0 complete",
                "4: 107.0–110.0 partial",
            ])
    }

    @Test func aRecordingInWhichTheLineWasNotCrossedHasNoLap() {
        let recordings: [ClosedRange<Double>] = [0...10, 40...50, 100...110]
        #expect(
            timed([2, 5, 103, 107], recordings: recordings) == [
                "0: 0.0–2.0 partial", "1: 2.0–5.0 complete", "2: 5.0–10.0 partial", "3: 103.0–107.0 complete",
                "4: 107.0–110.0 partial",
            ])
        // Nor is the driving before the first crossing a lap anywhere but in the first recording.
        #expect(
            timed([103, 107], recordings: recordings) == [
                "0: 0.0–10.0 partial", "1: 103.0–107.0 complete", "2: 107.0–110.0 partial",
            ])
    }

    /// The warm-up crossings to skip are the session's first, not each recording's.
    @Test func theCrossingsToSkipAreCountedOnce() {
        #expect(
            timed([2, 5, 8, 103, 107], ignoreFirst: 1, recordings: Self.twoOutings) == [
                "0: 0.0–5.0 partial", "1: 5.0–8.0 complete", "2: 8.0–10.0 partial", "3: 103.0–107.0 complete",
                "4: 107.0–110.0 partial",
            ])
    }

    @Test func aSessionRecordedInOneGoIsTimedAsItAlwaysWas() {
        let crossings = [2.0, 5, 8, 103, 107]
        let asEver = [
            "0: 0.0–2.0 partial", "1: 2.0–5.0 complete", "2: 5.0–8.0 complete", "3: 8.0–103.0 complete",
            "4: 103.0–107.0 complete", "5: 107.0–110.0 partial",
        ]
        #expect(timed(crossings, recordings: []) == asEver)
        #expect(timed(crossings, recordings: [0...110]) == asEver)
        #expect(timed([], recordings: Self.twoOutings) == ["0: 0.0–110.0 partial"])
    }

    /// A table's recordings reach the line's laps: the lap the stop cut short ends with its
    /// recording, and the one before is still the best.
    @Test func aTableTimedFromALineKeepsItsLapsInsideItsRecordings() throws {
        // East along a straight and back round, a lap every 4 s; the line is half-way along it.
        func place(_ time: Double) -> (latitude: Double, longitude: Double) {
            let angle = (time - 1) / 4 * 2 * Double.pi
            return (47 + 0.0005 * cos(angle), 8 + 0.0005 * sin(angle))
        }
        let times = Array(stride(from: 0.0, through: 10, by: 0.25)) + Array(stride(from: 100.0, through: 110, by: 0.25))
        var table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                RawColumn(name: "latitude", suggestedRole: .latitude, values: times.map { place($0).latitude }),
                RawColumn(name: "longitude", suggestedRole: .longitude, values: times.map { place($0).longitude }),
            ])
        table.recordings = Self.twoOutings
        var options = SessionBuilder.Options()
        options.finishLine = FinishLine(latitude: 47.0005, longitude: 8, headingDegrees: 90)
        let laps = SessionBuilder.build(table, options: options).laps
        #expect(laps.allSatisfy { ($0.end ?? 0) <= 10 || $0.start >= 100 }, "none runs across the stop")
        #expect(laps.filter(\.isComplete).allSatisfy { abs(($0.duration ?? 0) - 4) < 0.01 })
        #expect(laps.filter(\.isComplete).count == 4)

        // Read as one recording, the lap begun at 9 s ends at 101 s.
        table.recordings = []
        let across = SessionBuilder.build(table, options: options).laps
        #expect(across.contains { $0.start < 10 && ($0.end ?? 0) > 100 })
    }

    /// A run of a point-to-point course is one recording's too: begun before the logger was
    /// stopped, it was not finished, and the finish crossed after the resume ends no run.
    @Test func noRunBeginsInOneRecordingAndFinishesInTheNext() {
        var session = ScriptedDrive.session(
            from: (-10, 0),
            [
                .stop(seconds: 5), .drive(toX: 200, y: 0, speed: 20), .drive(toX: 200, y: 100, speed: 20),
                .drive(toX: 50, y: 100, speed: 20), .stop(seconds: 5),
            ])
        let (start, finish) = (RunDetectorTests.start, RunDetectorTests.finish)
        let whole = RunDetector.detect(in: session, start: start, finish: finish).listed
        #expect(whole.count == 1 && whole.allSatisfy(\.isComplete))
        let end = session.timeRange?.upperBound ?? 0
        // The logger stopped 8 s in, on course, and was started again 4 s later.
        session.recordings = [0...8, 12...end]
        let stopped = RunDetector.detect(in: session, start: start, finish: finish).listed
        #expect(stopped.count == 1)
        #expect(stopped.first?.isComplete == false && stopped.first?.end == 8)
    }

    // MARK: - Suggested from the driving

    /// Any line of a circuit has a lap across the stop, unless it is known that there was one: then none repeats.
    @Test func aStopDoesNotHideWhereTheLapsRepeat() throws {
        let times = Array(stride(from: 0.0, through: 10, by: 0.25)) + Array(stride(from: 100.0, through: 110, by: 0.25))
        func column(_ name: String, _ role: ChannelRole, _ value: (Double) -> Double) -> RawColumn {
            RawColumn(name: name, suggestedRole: role, values: times.map { value(($0 - 1) / 4 * 2 * .pi) })
        }
        var table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                column("latitude", .latitude) { 47 + 0.0005 * cos($0) },
                column("longitude", .longitude) { 8 + 0.0005 * sin($0) },
            ])
        table.recordings = Self.twoOutings
        let session = SessionBuilder.build(table)
        let suggestion = try #require(StartFinishFinder.suggest(in: session))
        #expect(suggestion.source == .trace && suggestion.spread < 0.05, "\(suggestion)")
    }

    /// A run the logger was stopped in the middle of is not one of those the suggested lines finish.
    @Test func aRunCutInTwoIsNotSaidToFinish() throws {
        var session = RunDetectorTests.autocross()
        let whole = try #require(RunLineFinder.suggest(in: session))
        let range = try #require(session.timeRange)
        // The first run sets off at 10 s and takes 52. It passes the finish at 30 s and the start again at 42: stopped
        // from before the one until after the other, neither part of it goes from line to line.
        session.recordings = [range.lowerBound...28, 44...range.upperBound]
        let cut = try #require(RunLineFinder.suggest(in: session))
        #expect(whole.finished == 2 && cut.finished == 1, "\(cut)")
    }
}
