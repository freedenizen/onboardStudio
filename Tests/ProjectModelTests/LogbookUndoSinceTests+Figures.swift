import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

// What was read from a session's file, when the edit taken back is what changed it, or when it was read since.
extension LogbookUndoSinceTests {
    private static let line = LapLineSpec(latitude: 1, longitude: 1)

    private static func timing(sectors: Int) -> SessionTiming {
        .own(line, sectors: SectorSpec(count: sectors))
    }

    private static func leaveOut(_ number: Int, best: Int, of entry: inout LogbookEntry) {
        entry.lapMarks.append(LapMark(time: Double(number) * 60, reason: .traffic))
        entry.laps[number - 1].notCounted = .traffic
        (entry.bestLap, entry.bestLapNumber) = (entry.laps[best - 1].seconds, best)
    }

    /// Import Logbook Export puts another Mac's newer copy of a session in place of this one's, with what was read of
    /// its file there: other figures, and with `newerLaps` other laps.
    @Test(arguments: [false, true], [nil, SessionTiming.own(line, sectors: SectorSpec())])
    func theFiguresAnImportBroughtAreTakenBackWithIt(newerLaps: Bool, timing: SessionTiming?) throws {
        let (logbook, folder) = (Self.logbook(), Self.logbook())
        defer { for book in [logbook, folder] { try? FileManager.default.removeItem(at: book.directory) } }
        var entry = Self.entry()
        (entry.lapTiming, entry.lapMeasurement) = (timing, 1)
        try logbook.save(entry)
        entry = try #require(logbook.entry(id: entry.id))
        var copy = entry
        (copy.car, copy.optimalLap, copy.topSpeed, copy.distanceMeters) = ("Blue", 55, 70, 9000)
        (copy.fastestRollingLap, copy.figuresMappingKey, copy.lapMeasurement) = (58, "theirs", 2)
        copy.corners = [
            .init(index: 0, label: "1", brakePointMeters: nil, minimumSpeed: 20, exitSpeed: 30, timeInCorner: 4)
        ]
        if newerLaps {
            copy.laps[0].seconds = 60.5
            copy.bestLap = 60.5
        }
        copy.modified = entry.modified.addingTimeInterval(60)
        try folder.save(copy, keepingModified: true)

        let before = logbook.snapshot()
        #expect(try LogbookTransfer.import(from: folder.directory, into: logbook).updated == 1)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        // Filed on a day by the import, too.
        let imported = try #require(logbook.entry(id: entry.id))
        var written = imported
        #expect(written.car == "Blue" && written.optimalLap == 55)
        written.projects = [.init(path: "/v/a.onboardproj", name: "a")]
        try logbook.save(written)

        for (step, whose, own) in [(change.reversed, entry, true), (change, imported, false)] {
            try logbook.apply(step)
            let found = try #require(logbook.entry(id: entry.id))
            var expected = whose
            (expected.projects, expected.modified) = (written.projects, found.modified)
            #expect(found == expected, "\(own ? "Undo" : "Redo")")
        }
    }

    @Test func aLapLeftOutSinceAnImportStaysOnTheFiguresTakenBack() throws {
        let (undone, _) = try Self.undone(Self.entry()) {
            ($0.optimalLap, $0.topSpeed, $0.lapMeasurement) = (55, 70, 1)
        } since: {
            Self.leaveOut(1, best: 2, of: &$0)
        }
        #expect(undone.lapMarks.count == 1 && undone.bestLapNumber == 2 && undone.topSpeed == nil)
        #expect(undone.optimalLap == nil && undone.needsReading(withMapping: ""))
    }

    /// The circuit's sectors are changed in a step of their own: the laps are the same ones.
    @Test func aLapsMarkTakenBackLeavesTheSectorsAndTheMarkFromSince() throws {
        var entry = Self.entry()
        entry.lapTiming = Self.timing(sectors: 2)
        for index in entry.laps.indices { entry.laps[index].sectors = [30, 30] }
        let (undone, redone) = try Self.undone(entry) {
            Self.leaveOut(1, best: 2, of: &$0)
        } since: {
            $0.lapTiming = Self.timing(sectors: 3)
            for index in $0.laps.indices { $0.laps[index].sectors = [20, 20, 20] }
            $0.optimalLap = 57
            Self.leaveOut(3, best: 2, of: &$0)
        }
        #expect(undone.lapMarks.map(\.time) == [180] && undone.laps.map(\.counts) == [true, true, false])
        #expect(undone.lapTiming == Self.timing(sectors: 3))
        #expect(undone.laps.allSatisfy { $0.sectors == [20, 20, 20] })
        #expect(undone.bestLapNumber == 1 && undone.optimalLap == nil && undone.needsReading(withMapping: ""))
        #expect(redone.lapMarks.map(\.time).sorted() == [60, 180] && redone.bestLapNumber == 2)
        #expect(redone.lapTiming == Self.timing(sectors: 3))
    }

    @Test func sectorsTakenBackLeaveTheLapLeftOutSince() throws {
        var entry = Self.entry()
        entry.lapTiming = Self.timing(sectors: 2)
        for index in entry.laps.indices { entry.laps[index].sectors = [30, 30] }
        let (undone, _) = try Self.undone(entry) {
            $0.lapTiming = Self.timing(sectors: 3)
            for index in $0.laps.indices { $0.laps[index].sectors = [20, 20, 20] }
        } since: {
            Self.leaveOut(1, best: 2, of: &$0)
        }
        #expect(undone.lapTiming == entry.lapTiming && undone.laps.allSatisfy { $0.sectors == [30, 30] })
        #expect(undone.lapMarks.count == 1 && undone.bestLapNumber == 2)
    }

    /// Nothing kept is of a lap that is now left out, or no longer is, should the file not be there to read again.
    @Test func theBestLapsCornersGoOnlyWhereAnotherLapIsTheBest() throws {
        var entry = Self.entry()
        entry.corners = [
            .init(index: 0, label: "1", brakePointMeters: nil, minimumSpeed: 20, exitSpeed: 30, timeInCorner: 4)
        ]
        entry.fastestRollingLap = 59.5
        for (left, stays) in [(3, true), (1, false)] {
            let (undone, _) = try Self.undone(entry) {
                Self.leaveOut(2, best: 1, of: &$0)
            } since: {
                Self.leaveOut(left, best: left == 1 ? 3 : 1, of: &$0)
            }
            #expect(undone.lapMarks.count == 1 && undone.optimalLap == nil && undone.fastestRollingLap == nil)
            #expect(undone.corners.isEmpty != stays && undone.bestLapNumber == (stays ? 1 : 2))
        }
    }
}
