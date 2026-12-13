import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// The import report's line for a session says what the Logbook calls it (#845): runs for a
/// session timed in runs, and what was timed for a straight-line log.
@Suite("Laps, runs and standing starts in the import lines (#845)")
struct TrackDayImportWordsTests {
    static func entry(laps: [LogbookEntry.LapRecord] = []) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/s.csv", contentHash: "s", byteCount: 1, importerID: "rc"), laps: laps)
        entry.trackName = "Stadium"
        return entry
    }

    @Test func aSessionOfLapsCountsLaps() {
        var entry = Self.entry(laps: [.init(number: 1, seconds: 61.5, isComplete: true)])
        entry.bestLap = 61.5
        #expect(TrackDayImport.Report.describe(entry) == "Stadium, 1 lap, best 1:01.50")
    }

    @Test func aSessionOfRunsCountsRuns() {
        var entry = Self.entry(laps: [
            .init(number: 1, seconds: 52.3, isComplete: true), .init(number: 2, seconds: 51.8, isComplete: true),
        ])
        entry.runLines = RunLines(
            start: LapLineSpec(latitude: 47, longitude: 8), finish: LapLineSpec(latitude: 47.001, longitude: 8))
        entry.bestLap = 51.8
        #expect(TrackDayImport.Report.describe(entry).hasPrefix("Stadium, 2 runs, best "))
        var none = Self.entry()
        none.runLines = entry.runLines
        #expect(TrackDayImport.Report.describe(none) == "Stadium, no runs")
    }

    @Test func aStraightLineLogSaysWhatWasTimed() {
        var entry = Self.entry()
        entry.performance = PerformanceRuns.Result(attempts: [
            .init(start: 10, end: 24, sampleHertz: 10), .init(start: 60, end: 73, sampleHertz: 10),
        ])
        #expect(TrackDayImport.Report.describe(entry) == "Stadium, 2 standing starts timed")
        entry.performance = PerformanceRuns.Result()
        #expect(TrackDayImport.Report.describe(entry) == "Stadium, no standing starts or stops found")
        // Not measured, as a camera's recording with no laps is not unasked: no laps, as before.
        entry.measuresPerformance = false
        #expect(TrackDayImport.Report.describe(entry) == "Stadium, no laps")
    }
}
