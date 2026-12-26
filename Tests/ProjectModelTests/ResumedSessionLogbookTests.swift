import Foundation
import Importers
import TelemetryKit
import Testing

@testable import ProjectModel

/// #1002 as the Logbook showed it: a whole track day in one resumed RaceChrono session was listed
/// as "8 complete of 28", every lap after the first outing partial and with no sector times, and
/// the first outing's quickest lap as the day's best.
///
/// `.archives/resumed-day.rcz` is laid out as the archive that was reported
/// (`Scripts/make-rcz-fixtures.py`): 32 laps over four outings, the quickest in the last.
@Suite("A resumed session in the Logbook (#1002)")
struct ResumedSessionLogbookTests {
    static let archive = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/.archives/resumed-day.rcz")

    func entry(_ options: SessionBuilder.Options = .init()) throws -> LogbookEntry {
        let session = try RCZImporter().importSession(at: Self.archive, options: options)
        var entry = LogbookEntry(
            file: .init(path: Self.archive.path, contentHash: "resumed", byteCount: 1, importerID: RCZImporter.id))
        entry.readLaps(of: session)
        return entry
    }

    @Test func twentyEightLapsOfThirtyTwoAreComplete() throws {
        let entry = try entry()
        #expect(entry.laps.map(\.number) == Array(1...32))
        #expect(entry.completeLapCount == 28)
        #expect(entry.laps.filter { !$0.isComplete }.map(\.number) == [9, 18, 25, 32])
    }

    @Test func theBestLapOfTheDayIsTheAfternoons() throws {
        let entry = try entry()
        #expect(entry.bestLapNumber == 30)
        #expect(abs(try #require(entry.bestLap) - 9.75) < 1e-6)
        #expect(try #require(entry.optimalLap) <= 9.75 + 1e-6)
    }

    /// Every lap after the first outing had dashes for sectors: there was no distance under it to
    /// place them by.
    @Test func everyCompleteLapHasItsSectorTimes() throws {
        let entry = try entry()
        for lap in entry.laps where lap.isComplete {
            let sectors = lap.sectors.compactMap(\.self)
            #expect(sectors.count == lap.sectors.count && !sectors.isEmpty, "lap \(lap.number)")
            #expect(abs(sectors.reduce(0, +) - (lap.seconds ?? 0)) < 0.05, "lap \(lap.number)")
        }
        #expect(entry.laps.filter { $0.number > 9 && $0.isComplete }.count == 20)
    }

    /// The distance of the day is every outing's, as `lengthDistance` in the file is.
    @Test func theDistanceIsTheWholeDays() throws {
        #expect(abs(try #require(try entry().distanceMeters) - 9_387.775) < 1)
    }

    /// A session read by a build before, as a project saved then goes on reading it.
    @Test func anEarlierBuildsReadingIsWhatWasReported() throws {
        var options = SessionBuilder.Options()
        options.legacyFirstRecordingOnly = true
        let entry = try entry(options)
        #expect(entry.laps.count == 28 && entry.completeLapCount == 8)
        #expect(entry.bestLapNumber == 4)
        #expect(
            entry.laps.filter { $0.number > 9 }.allSatisfy { !$0.isComplete && $0.sectors.allSatisfy { $0 == nil } })
    }
}
