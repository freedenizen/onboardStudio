import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

@Suite("The laps said of a line, of a session in two recordings")
struct SessionTimingStopsTests {
    /// What the sheet says of a line before Done is what reading the file with that line gives.
    @Test func thePreviewEndsALapWhereTheLoggerStopped() throws {
        let url = TrackDayImportTests.fixtures.appending(path: ".resumed/racechrono-v3-resumed.csv")
        let file = try FormatDetector.importSession(at: url)
        // The line of the file's own laps, where its lap 2 begins.
        let second = try #require(file.laps.first { $0.number == 2 })
        let line = try #require(LapDetector.finishLine(at: second.start, in: file))
        var options = SessionBuilder.Options()
        options.finishLine = line
        let read = try FormatDetector.importSession(at: url, options: options)
        let said = file.timed(by: LapLineSpec(suggested: line))
        func listed(_ laps: [Lap]) -> [String] {
            laps.map {
                String(format: "%d %.1f %@", $0.number, $0.duration ?? -1, $0.isComplete ? "complete" : "partial")
            }
        }
        #expect(listed(said.laps) == listed(read.laps))
        #expect(read.laps.allSatisfy { ($0.duration ?? 0) < 60 }, "No lap is as long as the stop")
        let preview = TimingPreview.make(
            of: file, line: LapLineSpec(suggested: line), sectors: SectorSpec(), marks: []
        ) { false }
        #expect(preview?.laps == TimedLaps(of: read))
    }

    /// The same of the line the driving suggests: the laps it is said to give are those it gives.
    @Test func aSuggestedLineIsSaidToGiveTheLapsItGives() throws {
        let url = TrackDayImportTests.fixtures.appending(path: ".resumed/racechrono-v3-resumed.csv")
        let suggestion = try #require(StartFinishFinder.suggest(in: FormatDetector.importSession(at: url)))
        var options = SessionBuilder.Options()
        options.finishLine = suggestion.line
        let read = try FormatDetector.importSession(at: url, options: options)
        #expect(suggestion.laps == read.laps.filter(\.isComplete).count)
    }
}
